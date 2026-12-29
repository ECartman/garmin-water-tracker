import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

//! Persisted settings and today's drinks. Entries from an earlier day read as empty.
(:background, :glance)
module WaterStore {
    const GOAL = "goal";
    // Set while Garmin Connect does not have the watch's goal yet.
    const GOAL_UNSENT = "goalUnsent";
    // Everything that changes with a drink, kept together so that it is saved with one write:
    // day, amounts, times, the two values below, pending and inFlight (see Sync.mc).
    const STATE = "state";
    // [day, ml] that Garmin adds to the goal of that day, for example after an activity.
    const GOAL_RAISE = "goalRaise";
    // [day, ml] added (or removed, when negative) in Garmin Connect instead of on the watch.
    const REMOTE = "remote";
    const MIN_GOAL = 1000;
    const MAX_GOAL = 10000;
    const MAX_TOTAL = 20000;
    const REMINDERS_ON = "remindersOn";
    const INTERVAL_MINUTES = "intervalMinutes";
    const START_HOUR = "startHour";
    const END_HOUR = "endHour";
    const LAST_REMINDER = "lastReminder";
    const DAY = "day";
    const AMOUNTS = "amounts";
    const TIMES = "times";

    function numberOr(key as String, fallback as Number) as Number {
        var value = Store.get(key);
        return value instanceof Number ? value : fallback;
    }

    //! The user's normal goal, which the settings show and change.
    function baseGoal() as Number { return numberOr(GOAL, 2500); }
    //! The goal that counts today.
    function goal() as Number { return baseGoal() + amountToday(GOAL_RAISE); }
    function intervalMinutes() as Number { return numberOr(INTERVAL_MINUTES, 60); }
    function startHour() as Number { return numberOr(START_HOUR, 8); }
    function endHour() as Number { return numberOr(END_HOUR, 21); }

    function remindersOn() as Boolean {
        var value = Store.get(REMINDERS_ON);
        return value instanceof Boolean ? value : true;
    }

    var _state as Dictionary<String, Object>?;
    var _dirty as Boolean = false;

    function state() as Dictionary<String, Object> {
        if (_state == null) {
            var saved = Store.get(STATE);
            if (saved instanceof Dictionary) {
                _state = saved as Dictionary<String, Object>;
            } else {
                // Versions before 0.5.7 saved each part on its own.
                var parts = {} as Dictionary<String, Object>;
                var keys = [DAY, AMOUNTS, TIMES, REMOTE, GOAL_RAISE, "pending", "inFlight"] as Array<String>;
                for (var i = 0; i < keys.size(); i++) {
                    var value = Store.get(keys[i]);
                    if (value != null) {
                        parts.put(keys[i], value);
                    }
                }
                _state = parts;
            }
        }
        return _state as Dictionary<String, Object>;
    }

    //! Changes the state in memory. Call commit when the change is complete.
    function change(key as String, value as Object?) as Void {
        if (value == null) {
            state().remove(key);
        } else {
            state().put(key, value);
        }
        _dirty = true;
    }

    function commit() as Void {
        if (_dirty) {
            _dirty = false;
            Store.set(STATE, state());
        }
    }

    function forget() as Void {
        _state = null;
        _dirty = false;
    }

    function today() as Number {
        var date = Time.Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        return date.year * 10000 + (date.month as Number) * 100 + date.day;
    }

    function todayList(key as String) as Array<Number> {
        var day = state()[DAY];
        if (!(day instanceof Number) || day != today()) {
            return [] as Array<Number>;
        }
        var list = state()[key];
        return list instanceof Array ? list as Array<Number> : [] as Array<Number>;
    }

    function amountToday(key as String) as Number {
        var item = state()[key];
        return item instanceof Array && item[0] == today() ? item[1] as Number : 0;
    }

    function setAmountToday(key as String, amount as Number) as Void {
        if (amount != amountToday(key)) {
            change(key, [today(), amount] as Array<Number>);
        }
    }

    function total() as Number {
        return ownTotal() + amountToday(REMOTE);
    }

    //! Water added on this watch today.
    function ownTotal() as Number {
        var amounts = todayList(AMOUNTS);
        var sum = 0;
        for (var i = 0; i < amounts.size(); i++) {
            sum += amounts[i];
        }
        return sum;
    }

    function lastDrinkTime() as Number {
        var times = todayList(TIMES);
        return times.size() > 0 ? times[times.size() - 1] : 0;
    }

    function save(amounts as Array<Number>, times as Array<Number>) as Void {
        change(DAY, today());
        change(AMOUNTS, amounts);
        change(TIMES, times);
    }

    function addDrink(amount as Number) as Void {
        var amounts = todayList(AMOUNTS);
        var times = todayList(TIMES);
        amounts.add(amount);
        times.add(Time.now().value());
        save(amounts, times);
    }

    //! Makes today's total equal to Garmin's without touching the watch's own drinks.
    //! Returns false for a total that makes no sense, which is ignored.
    function matchTotal(wanted as Number) as Boolean {
        if (wanted > MAX_TOTAL) {
            return false;
        }
        setAmountToday(REMOTE, (wanted < 0 ? 0 : wanted) - ownTotal());
        return true;
    }

    //! Takes over Garmin's goal. Returns false for a goal outside the limits, which is ignored.
    function matchGoal(base as Number, forToday as Number, keepBase as Boolean) as Boolean {
        if (base < MIN_GOAL || base > MAX_GOAL) {
            return false;
        }
        if (!keepBase && base != baseGoal()) {
            Store.set(GOAL, base);
        }
        setAmountToday(GOAL_RAISE, forToday > base && forToday <= 2 * MAX_GOAL ? forToday - base : 0);
        return true;
    }

    function canUndo() as Boolean {
        return todayList(AMOUNTS).size() > 0 && total() > 0;
    }

    //! Returns the removed amount, or 0 when there was nothing to undo. It can be less than
    //! the last drink when water was removed in Garmin Connect, so the total never goes below 0.
    function undo() as Number {
        var amounts = todayList(AMOUNTS);
        var times = todayList(TIMES);
        var count = amounts.size();
        var before = total();
        if (count == 0 || before <= 0) {
            return 0;
        }
        save(amounts.slice(0, count - 1), times.slice(0, count - 1));
        if (total() < 0) {
            matchTotal(0);
        }
        return before - total();
    }
}
