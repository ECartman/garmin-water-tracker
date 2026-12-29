import Toybox.Application;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.WatchUi;

(:background, :glance)
class WaterApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    (:typecheck(disableGlanceCheck))
    function getServiceDelegate() as [System.ServiceDelegate] {
        return [new ReminderService()];
    }

    (:typecheck(disableBackgroundCheck))
    function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new WaterGlance()];
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        Notifications.registerForNotificationMessages(method(:onNotification));
        Log.add("open " + Log.stamp());
        Reminders.schedule();
        getSyncer().start();
        var view = new WaterView();
        mainView = view;
        return [view, new WaterDelegate()];
    }

    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))
    function onNotification(message as Notifications.NotificationMessage) as Void {
        var amount = message.action;
        // A reminder answered on a later day must not count toward that day.
        if (message.type == Notifications.NOTIFICATION_MESSAGE_TYPE_SELECTED
                && amount instanceof Number && WaterStore.today().equals(message.data)) {
            Drinks.add(amount);
            // The water screen, which normally does this, may not be open.
            Screen.setReminder();
        }
    }
}
