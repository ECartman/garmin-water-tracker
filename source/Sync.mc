import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

module SyncCodes {
    //! Only Garmin's own "invalid login" answers count. 403 and 429 can be a temporary block,
    //! 5xx is an outage and negative codes never reached Garmin.
    function isLoginRejected(refreshCode as Number) as Boolean {
        return refreshCode == 400 || refreshCode == 401;
    }

    //! No phone, no internet or no reply in time.
    function isOffline(code as Number) as Boolean {
        return code == Communications.NETWORK_REQUEST_TIMED_OUT || (code < 0 && code > -200);
    }
}

//! Sends each day's net change and the goal to Garmin Connect, and takes over what was changed there.
//! Unsent changes stay in storage and win over Garmin's values.
class Syncer {
    enum State { IDLE, BUSY, WAITING, SIGN_IN }

    private const PENDING = "pending";
    // [day, amount, Garmin's total before sending or -1]
    private const IN_FLIGHT = "inFlight";
    private const MAX_SENDS = 2;
    private const SETTLE_MS = 1000;
    // Sending disturbs the animation, so it waits for calm water, but not longer than this.
    private const CALM_CHECK_MS = 400;
    private const MAX_WAITS = 10;
    // Garmin may still give the old values for a moment after a change.
    private const STALE_SECONDS = 60;

    var state as State = IDLE;
    var offline as Boolean = false;
    //! Set when the user should be told about a refused login.
    var promptDue as Boolean = false;
    //! Garmin answered, but did not take the goal.
    var goalRefused as Boolean = false;
    //! Garmin's own values made no sense, so the watch did not take them.
    var goalIgnored as Boolean = false;
    var waterIgnored as Boolean = false;
    private var _login as Login?;
    private var _readDay as Number = 0;
    private var _pulled as Boolean = false;
    private var _goalSending as Number = 0;
    private var _goalSentAt as Number = 0;
    // [day, Garmin's total before sending, amount, time] of the last accepted change.
    private var _lastSent as Array<Number>?;
    private var _refreshed as Boolean = false;
    private var _sends as Number = 0;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _settling as Boolean = false;
    private var _waits as Number = 0;
    private var _startedAt as Number = 0;

    function initialize() {
        if (Tokens.paired() && Tokens.rejected()) {
            state = SIGN_IN;
        } else if (pendingDays().size() > 0 || inFlight() != null || goalUnsent()) {
            state = WAITING;
        }
    }

    private function pendingDays() as Dictionary<Number, Number> {
        var pending = Application.Storage.getValue(PENDING);
        return pending instanceof Dictionary ? pending as Dictionary<Number, Number> : {} as Dictionary<Number, Number>;
    }

    private function inFlight() as Array<Number>? {
        var item = Application.Storage.getValue(IN_FLIGHT);
        return item instanceof Array ? item as Array<Number> : null;
    }

    private function setInFlight(item as Array<Number>) as Void {
        Application.Storage.setValue(IN_FLIGHT, item as Array<Application.Storage.ValueType>);
    }

    private function goalUnsent() as Boolean {
        return Application.Storage.getValue(WaterStore.GOAL_UNSENT) != null;
    }

    function goalChanged() as Void {
        // Before pairing, Garmin's goal is the one to keep.
        if (Tokens.paired()) {
            Application.Storage.setValue(WaterStore.GOAL_UNSENT, true);
            start();
        }
    }

    private function addPending(day as Number, amount as Number) as Void {
        var pending = pendingDays();
        if (!Tokens.paired()) {
            // Only today's water is sent when a login is added later.
            var days = pending.keys();
            for (var i = 0; i < days.size(); i++) {
                if (days[i] != day) {
                    pending.remove(days[i]);
                }
            }
        }
        var current = pending[day];
        var total = (current == null ? 0 : current) + amount;
        if (total == 0) {
            pending.remove(day);
        } else {
            pending.put(day, total);
        }
        Application.Storage.setValue(PENDING, pending as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);
    }

    // A change that never left the watch can still be cancelled by an undo.
    private function takeBackUnsent() as Void {
        var item = inFlight();
        if (item != null && item[2] < 0) {
            Application.Storage.deleteValue(IN_FLIGHT);
            addPending(item[0], item[1]);
        }
    }

    //! Saves the change now, then sends the day's net amount once the taps stop.
    function queue(amount as Number) as Void {
        addPending(WaterStore.today(), amount);
        if (!Tokens.paired()) {
            return;
        }
        _timer.stop();
        _waits = 0;
        _timer.start(method(:startWhenCalm), SETTLE_MS, false);
        _settling = true;
        if (state == IDLE) {
            state = WAITING;
        }
    }

    function startWhenCalm() as Void {
        if (Screen.moving && _waits < MAX_WAITS) {
            _waits++;
            _timer.start(method(:startWhenCalm), CALM_CHECK_MS, false);
        } else {
            start();
        }
    }

    function start() as Void {
        _timer.stop();
        _settling = false;
        if (state == BUSY || !Tokens.paired()) {
            return;
        }
        if (Tokens.rejected()) {
            finish(SIGN_IN);
            return;
        }
        // Decrypting takes long enough to disturb the animation, so it is done once while the app is open.
        if (_login == null) {
            _login = Tokens.load();
        }
        if (_login == null) {
            reject();
            return;
        }
        takeBackUnsent();
        offline = false;
        goalRefused = false;
        _pulled = false;
        _refreshed = false;
        _sends = 0;
        state = BUSY;
        _startedAt = System.getTimer();
        next();
    }

    //! The user asked to try a refused login once more.
    function retry() as Void {
        Tokens.clearRejected();
        start();
    }

    //! The stored login was replaced or removed.
    function forgetLogin() as Void {
        _login = null;
    }

    function reset() as Void {
        forgetLogin();
        _timer.stop();
        _settling = false;
        Application.Storage.deleteValue(PENDING);
        Application.Storage.deleteValue(IN_FLIGHT);
        Application.Storage.deleteValue(WaterStore.GOAL_UNSENT);
        finish(IDLE);
    }

    private function reject() as Void {
        forgetLogin();
        Tokens.setRejected();
        promptDue = true;
        finish(SIGN_IN);
    }

    private function wait(code as Number) as Void {
        offline = SyncCodes.isOffline(code);
        finish(WAITING);
    }

    private function finish(result as State) as Void {
        if (state == BUSY) {
            Log.add((result == IDLE ? "sync ok " : "sync stopped ") + (System.getTimer() - _startedAt) + " ms");
        }
        state = result;
        Screen.changed();
    }

    private function next() as Void {
        if (inFlight() == null) {
            var pending = pendingDays();
            var days = pending.keys();
            if (days.size() == 0) {
                // The goal goes last: a refused goal must not hold back the water.
                if (!_pulled) {
                    readDay(WaterStore.today());
                } else if (goalUnsent()) {
                    sendGoal();
                } else {
                    finish(IDLE);
                }
                return;
            }
            if (_settling) {
                finish(WAITING);
                return;
            }
            var day = days[0] as Number;
            setInFlight([day, pending[day] as Number, -1] as Array<Number>);
            pending.remove(day);
            Application.Storage.setValue(PENDING, pending as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);
            _sends = 0;
        }
        readDay((inFlight() as Array<Number>)[0]);
    }

    private function dateText(day as Number) as String {
        return Lang.format("$1$-$2$-$3$", [day / 10000, (day / 100 % 100).format("%02d"), (day % 100).format("%02d")]);
    }

    private function requestHeaders(authorization as String, contentType as Communications.HttpRequestContentType) as Dictionary {
        return { "Authorization" => authorization, "Accept" => "application/json", "Content-Type" => contentType };
    }

    // Reading the total first is what tells a lost reply apart from a lost request.
    private function readDay(day as Number) as Void {
        _readDay = day;
        Screen.changed();
        Communications.makeWebRequest(Endpoints.API + "/usersummary-service/usersummary/hydration/allData/" + dateText(day), null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => requestHeaders("Bearer " + (_login as Login).accessToken, Communications.REQUEST_CONTENT_TYPE_JSON),
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onTotal));
    }

    function onTotal(code as Number, data as Dictionary or String or Null) as Void {
        if (code != 200 || !(data instanceof Dictionary)) {
            onFailure(code);
            return;
        }
        var total = takeOver(_readDay, data);
        if (_readDay == WaterStore.today()) {
            _pulled = true;
        }
        var item = inFlight();
        if (item == null || item[0] != _readDay) {
            next();
            return;
        }
        if (arrived(item, total)) {
            Application.Storage.deleteValue(IN_FLIGHT);
            next();
            return;
        }
        if (_sends >= MAX_SENDS) {
            finish(WAITING);
            return;
        }
        _sends++;
        item[2] = total;
        setInFlight(item);
        send(item);
    }

    private function whole(value as Object?) as Number {
        return value == null ? 0 : Math.round((value as Float).toFloat()).toNumber();
    }

    private function arrived(item as Array<Number>, total as Number) as Boolean {
        return item[2] >= 0 && (total - item[2] - item[1]).abs() <= 1;
    }

    //! Brings today's water and goal on the watch in line with Garmin's reply. Returns Garmin's total.
    function takeOver(day as Number, data as Dictionary) as Number {
        var total = whole(data["valueInML"]);
        var now = Time.now().value();
        var last = _lastSent;
        if (last != null && last[0] == day && (total - last[1]).abs() <= 1 && now - last[3] < STALE_SECONDS) {
            total += last[2];
        }
        if (day != WaterStore.today()) {
            return total;
        }
        var waiting = pendingDays()[day];
        var unsent = waiting == null ? 0 : waiting as Number;
        var item = inFlight();
        if (item != null && item[0] == day && !arrived(item, total)) {
            unsent += item[1];
        }
        var wasTotal = WaterStore.total();
        var wasGoal = WaterStore.goal();
        waterIgnored = !WaterStore.matchTotal(total + unsent);

        var goal = whole(data["goalInML"]);
        var base = data["baseGoalInML"] == null ? goal : whole(data["baseGoalInML"]);
        var keepBase = goalUnsent() || now - _goalSentAt < STALE_SECONDS;
        goalIgnored = !WaterStore.matchGoal(base, goal, keepBase) && base != 0 && !keepBase;
        // The goal may be reached now, or not any more.
        if (wasTotal != WaterStore.total() || wasGoal != WaterStore.goal()) {
            Reminders.schedule();
        }
        return total;
    }

    private function sendGoal() as Void {
        _goalSending = WaterStore.baseGoal();
        Screen.changed();
        Communications.makeWebRequest(Endpoints.API + "/goal-service/goal/user/effective/hydration/" + dateText(WaterStore.today()),
            { "goalType" => "HYDRATION", "goalValue" => _goalSending } as Dictionary<Object, Object>, {
            :method => Communications.HTTP_REQUEST_METHOD_PUT,
            :headers => requestHeaders("Bearer " + (_login as Login).accessToken, Communications.REQUEST_CONTENT_TYPE_JSON),
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onGoalSent));
    }

    function onGoalSent(code as Number, data as Dictionary or String or Null) as Void {
        if (code < 200 || code >= 300) {
            Log.add("goal code " + code);
            goalRefused = code >= 400 && code < 500 && code != 401 && code != 403 && code != 429;
            onFailure(code);
            return;
        }
        // Garmin's goal field does not name its unit, so check that it understood the number.
        if (data instanceof Dictionary && data["goalValue"] != null && (whole(data["goalValue"]) - _goalSending).abs() > 1) {
            goalRefused = true;
            finish(WAITING);
            return;
        }
        _goalSentAt = Time.now().value();
        if (WaterStore.baseGoal() == _goalSending) {
            Application.Storage.deleteValue(WaterStore.GOAL_UNSENT);
        }
        next();
    }

    private function send(item as Array<Number>) as Void {
        var time = "12:00:00";
        if (item[0] == WaterStore.today()) {
            var clock = System.getClockTime();
            time = Lang.format("$1$:$2$:$3$", [clock.hour.format("%02d"), clock.min.format("%02d"), clock.sec.format("%02d")]);
        }
        var login = _login as Login;
        var body = {
            "calendarDate" => dateText(item[0]),
            "timestampLocal" => dateText(item[0]) + "T" + time + ".000",
            "valueInML" => item[1]
        };
        if (!login.profileId.equals("")) {
            body.put("userProfileId", login.profileId.toNumber());
        }
        Communications.makeWebRequest(Endpoints.API + "/usersummary-service/usersummary/hydration/log", body as Dictionary<Object, Object>, {
            :method => Communications.HTTP_REQUEST_METHOD_PUT,
            :headers => requestHeaders("Bearer " + login.accessToken, Communications.REQUEST_CONTENT_TYPE_JSON),
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onSent));
    }

    function onSent(code as Number, data as Dictionary or String or Null) as Void {
        if (code >= 200 && code < 300) {
            var item = inFlight() as Array<Number>;
            _lastSent = [item[0], item[2], item[1], Time.now().value()] as Array<Number>;
            Application.Storage.deleteValue(IN_FLIGHT);
            next();
        } else if (code <= -300) {
            // The drink may have arrived even though the reply did not.
            readDay((inFlight() as Array<Number>)[0]);
        } else {
            onFailure(code);
        }
    }

    private function onFailure(code as Number) as Void {
        Log.add("sync code " + code);
        if (code != 401) {
            wait(code);
        } else if (_refreshed) {
            reject();
        } else {
            _refreshed = true;
            var login = _login as Login;
            var basic = Vault.toBase64(Vault.bytes(login.clientId + ":"));
            Communications.makeWebRequest(Endpoints.TOKEN, {
                "grant_type" => "refresh_token", "client_id" => login.clientId, "refresh_token" => login.refreshToken
            } as Dictionary<Object, Object>, {
                :method => Communications.HTTP_REQUEST_METHOD_POST,
                :headers => requestHeaders("Basic " + basic, Communications.REQUEST_CONTENT_TYPE_URL_ENCODED),
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
            }, method(:onRefreshed));
        }
    }

    function onRefreshed(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary && data["access_token"] instanceof String) {
            var login = _login as Login;
            login.accessToken = data["access_token"] as String;
            if (data["refresh_token"] instanceof String) {
                login.refreshToken = data["refresh_token"] as String;
            }
            Log.add("login renewed");
            // Garmin may cancel the old refresh token, so keep the new one before anything else.
            Tokens.save(login);
            next();
            return;
        }
        Log.add("login renewal code " + code);
        if (SyncCodes.isLoginRejected(code)) {
            reject();
        } else {
            wait(code);
        }
    }
}

var syncer as Syncer?;

function getSyncer() as Syncer {
    if (syncer == null) {
        syncer = new Syncer();
    }
    return syncer as Syncer;
}
