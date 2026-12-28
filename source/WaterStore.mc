import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

//! Persisted settings and today's drinks. Entries from an earlier day read as empty.
(:background, :glance)
module WaterStore {
    const GOAL = "goal";
    const REMINDERS_ON = "remindersOn";
    const INTERVAL_MINUTES = "intervalMinutes";
    const START_HOUR = "startHour";
    const END_HOUR = "endHour";
    const LAST_REMINDER = "lastReminder";
    const DAY = "day";
    const AMOUNTS = "amounts";
    const TIMES = "times";

    function numberOr(key as String, fallback as Number) as Number {
        var value = Application.Storage.getValue(key);
        return value instanceof Number ? value : fallback;
    }

    function goal() as Number { return numberOr(GOAL, 2500); }
    function intervalMinutes() as Number { return numberOr(INTERVAL_MINUTES, 60); }
    function startHour() as Number { return numberOr(START_HOUR, 8); }
    function endHour() as Number { return numberOr(END_HOUR, 21); }

    function remindersOn() as Boolean {
        var value = Application.Storage.getValue(REMINDERS_ON);
        return value instanceof Boolean ? value : true;
    }

    function today() as Number {
        var date = Time.Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        return date.year * 10000 + (date.month as Number) * 100 + date.day;
    }

    function todayList(key as String) as Array<Number> {
        if (numberOr(DAY, 0) != today()) {
            return [] as Array<Number>;
        }
        var list = Application.Storage.getValue(key);
        return list instanceof Array ? list as Array<Number> : [] as Array<Number>;
    }

    function total() as Number {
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
        Application.Storage.setValue(DAY, today());
        Application.Storage.setValue(AMOUNTS, amounts as Array<Application.Storage.ValueType>);
        Application.Storage.setValue(TIMES, times as Array<Application.Storage.ValueType>);
    }

    function addDrink(amount as Number) as Void {
        var amounts = todayList(AMOUNTS);
        var times = todayList(TIMES);
        amounts.add(amount);
        times.add(Time.now().value());
        save(amounts, times);
    }

    //! Returns the removed amount, or 0 when there was nothing to undo.
    function undo() as Number {
        var amounts = todayList(AMOUNTS);
        var times = todayList(TIMES);
        var count = amounts.size();
        if (count == 0) {
            return 0;
        }
        save(amounts.slice(0, count - 1), times.slice(0, count - 1));
        return amounts[count - 1];
    }
}
