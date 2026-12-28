import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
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

//! Sends each day's net change to Garmin Connect. Unsent changes stay in storage.
class Syncer {
    enum State { IDLE, BUSY, WAITING, SIGN_IN }

    private const PENDING = "pending";
    // [day, amount, Garmin's total before sending or -1]
    private const IN_FLIGHT = "inFlight";
    private const MAX_SENDS = 2;
    private const SETTLE_MS = 1000;

    var state as State = IDLE;
    var offline as Boolean = false;
    //! Set when the user should be told about a refused login.
    var promptDue as Boolean = false;
    private var _login as Login?;
    private var _refreshed as Boolean = false;
    private var _sends as Number = 0;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _settling as Boolean = false;

    function initialize() {
        if (Tokens.paired() && Tokens.rejected()) {
            state = SIGN_IN;
        } else if (pendingDays().size() > 0 || inFlight() != null) {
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

    //! Saves the change now, then sends the day's net amount once the taps stop.
    function queue(amount as Number) as Void {
        if (!Tokens.paired()) {
            return;
        }
        var pending = pendingDays();
        var day = WaterStore.today();
        var current = pending[day];
        var total = (current == null ? 0 : current) + amount;
        if (total == 0) {
            pending.remove(day);
        } else {
            pending.put(day, total);
        }
        Application.Storage.setValue(PENDING, pending as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);
        _timer.stop();
        _timer.start(method(:start), SETTLE_MS, false);
        _settling = true;
        if (state == IDLE) {
            state = WAITING;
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
        _login = Tokens.load();
        if (_login == null) {
            reject();
            return;
        }
        offline = false;
        _refreshed = false;
        _sends = 0;
        state = BUSY;
        next();
    }

    //! The user asked to try a refused login once more.
    function retry() as Void {
        Tokens.clearRejected();
        start();
    }

    function reset() as Void {
        _timer.stop();
        _settling = false;
        Application.Storage.deleteValue(PENDING);
        Application.Storage.deleteValue(IN_FLIGHT);
        finish(IDLE);
    }

    private function reject() as Void {
        Tokens.setRejected();
        promptDue = true;
        finish(SIGN_IN);
    }

    private function wait(code as Number) as Void {
        offline = SyncCodes.isOffline(code);
        finish(WAITING);
    }

    private function finish(result as State) as Void {
        state = result;
        _login = null;
        WatchUi.requestUpdate();
    }

    private function next() as Void {
        if (inFlight() == null) {
            var pending = pendingDays();
            var days = pending.keys();
            if (days.size() == 0) {
                finish(IDLE);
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
        WatchUi.requestUpdate();
        readTotal();
    }

    private function dateText(day as Number) as String {
        return Lang.format("$1$-$2$-$3$", [day / 10000, (day / 100 % 100).format("%02d"), (day % 100).format("%02d")]);
    }

    private function requestHeaders(authorization as String, contentType as Communications.HttpRequestContentType) as Dictionary {
        return { "Authorization" => authorization, "Accept" => "application/json", "Content-Type" => contentType };
    }

    // Reading the total first is what tells a lost reply apart from a lost request.
    private function readTotal() as Void {
        var item = inFlight() as Array<Number>;
        Communications.makeWebRequest(Endpoints.API + "/usersummary-service/usersummary/hydration/daily/" + dateText(item[0]), null, {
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
        var value = data["valueInML"];
        var total = value == null ? 0 : (value as Float).toNumber();
        var item = inFlight() as Array<Number>;
        if (item[2] >= 0 && (total - item[2] - item[1]).abs() <= 1) {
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
            Application.Storage.deleteValue(IN_FLIGHT);
            next();
        } else if (code <= -300) {
            // The drink may have arrived even though the reply did not.
            readTotal();
        } else {
            onFailure(code);
        }
    }

    private function onFailure(code as Number) as Void {
        System.println("sync code " + code);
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
            // Garmin may cancel the old refresh token, so keep the new one before anything else.
            Tokens.save(login);
            next();
            return;
        }
        System.println("refresh code " + code);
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
