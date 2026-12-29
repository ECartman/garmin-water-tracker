import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;

(:background)
module Reminders {
    const HOUR = 3600;
    const DAY = 86400;
    // Background events can fire slightly early or late.
    const TOLERANCE = 300;

    //! All times are epoch seconds; midnight is the start of the local day.
    function nextTime(now as Number, midnight as Number, lastEvent as Number, goalReached as Boolean,
                      interval as Number, startHour as Number, endHour as Number) as Number {
        var start = midnight + startHour * HOUR;
        var end = midnight + endHour * HOUR;
        if (goalReached) {
            return start + DAY;
        }
        var candidate = lastEvent + interval;
        if (candidate <= now) {
            candidate = now < start ? start : now + interval;
        }
        if (candidate < start) {
            return start;
        }
        return candidate > end ? start + DAY : candidate;
    }

    function isDue(now as Number, midnight as Number, lastDrink as Number, goalReached as Boolean,
                   interval as Number, startHour as Number, endHour as Number) as Boolean {
        return !goalReached
            && now >= midnight + startHour * HOUR - TOLERANCE
            && now <= midnight + endHour * HOUR + TOLERANCE
            && now - lastDrink >= interval - TOLERANCE;
    }

    function schedule() as Void {
        if (!WaterStore.remindersOn()) {
            Background.deleteTemporalEvent();
            return;
        }
        var lastDrink = WaterStore.lastDrinkTime();
        var saved = Store.getFresh(WaterStore.LAST_REMINDER);
        var lastReminder = saved instanceof Number ? saved : 0;
        var next = nextTime(Time.now().value(), Time.today().value(),
            lastDrink > lastReminder ? lastDrink : lastReminder,
            WaterStore.total() >= WaterStore.goal(), WaterStore.intervalMinutes() * 60,
            WaterStore.startHour(), WaterStore.endHour());
        // Connect IQ rejects events less than five minutes after the previous one.
        var lastEvent = Background.getLastTemporalEventTime();
        if (lastEvent != null && next < lastEvent.value() + 300) {
            next = lastEvent.value() + 300;
        }
        Background.registerForTemporalEvent(new Time.Moment(next));
    }

    function show() as Void {
        var progress = WaterStore.total() + " / " + WaterStore.goal() + " ml";
        Notifications.showNotification("Time to drink", progress, {
            :body => progress,
            :data => WaterStore.today(),
            :actions => [
                { :label => "+250 ml", :data => 250 },
                { :label => "+500 ml", :data => 500 },
                { :label => "+750 ml", :data => 750 }
            ] as Array<Notifications.Action>
        });
    }
}

(:background)
class ReminderService extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        var now = Time.now().value();
        if (WaterStore.remindersOn() && Reminders.isDue(now, Time.today().value(), WaterStore.lastDrinkTime(),
                WaterStore.total() >= WaterStore.goal(), WaterStore.intervalMinutes() * 60,
                WaterStore.startHour(), WaterStore.endHour())) {
            Reminders.show();
            Store.set(WaterStore.LAST_REMINDER, now);
        }
        Reminders.schedule();
        Background.exit(null);
    }
}
