import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

module Settings {
    function label(key as String, value as Number) as String {
        if (key.equals(WaterStore.GOAL)) {
            return value + " ml";
        }
        return key.equals(WaterStore.INTERVAL_MINUTES) ? value + " min" : value + ":00";
    }

    function open() as Void {
        var menu = new WatchUi.Menu2({ :title => "Settings" });
        addItem(menu, "Daily goal", WaterStore.GOAL, WaterStore.goal());
        menu.addItem(new WatchUi.ToggleMenuItem("Reminders", null, WaterStore.REMINDERS_ON, WaterStore.remindersOn(), null));
        addItem(menu, "Remind every", WaterStore.INTERVAL_MINUTES, WaterStore.intervalMinutes());
        addItem(menu, "First reminder", WaterStore.START_HOUR, WaterStore.startHour());
        addItem(menu, "Last reminder", WaterStore.END_HOUR, WaterStore.endHour());
        if (Tokens.paired()) {
            menu.addItem(new WatchUi.MenuItem("Disconnect Garmin", "Stop syncing", :disconnect, null));
        }
        WatchUi.pushView(menu, new SettingsDelegate(), WatchUi.SLIDE_UP);
    }

    function addItem(menu as WatchUi.Menu2, title as String, key as String, value as Number) as Void {
        menu.addItem(new WatchUi.MenuItem(title, label(key, value), key, null));
    }

    function choices(key as String) as Array<Number> {
        if (key.equals(WaterStore.INTERVAL_MINUTES)) {
            return [30, 45, 60, 90, 120, 180] as Array<Number>;
        }
        var first = 1000;
        var last = 5000;
        var step = 100;
        if (key.equals(WaterStore.START_HOUR)) {
            first = 5;
            last = 12;
            step = 1;
        } else if (key.equals(WaterStore.END_HOUR)) {
            first = 13;
            last = 23;
            step = 1;
        }
        var values = [] as Array<Number>;
        for (var value = first; value <= last; value += step) {
            values.add(value);
        }
        return values;
    }
}

class SettingsDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (item.getId() == :disconnect) {
            Tokens.forget();
            getSyncer().reset();
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            return;
        }
        var key = item.getId() as String;
        if (item instanceof WatchUi.ToggleMenuItem) {
            Application.Storage.setValue(key, item.isEnabled());
            Reminders.schedule();
            return;
        }
        var current = key.equals(WaterStore.GOAL) ? WaterStore.goal()
            : key.equals(WaterStore.INTERVAL_MINUTES) ? WaterStore.intervalMinutes()
            : key.equals(WaterStore.START_HOUR) ? WaterStore.startHour() : WaterStore.endHour();
        var menu = new WatchUi.Menu2({ :title => item.getLabel() });
        var values = Settings.choices(key);
        for (var i = 0; i < values.size(); i++) {
            menu.addItem(new WatchUi.MenuItem(Settings.label(key, values[i]), null, values[i], null));
            if (values[i] == current) {
                menu.setFocus(i);
            }
        }
        WatchUi.pushView(menu, new ChoiceDelegate(key, item), WatchUi.SLIDE_LEFT);
    }
}

class ChoiceDelegate extends WatchUi.Menu2InputDelegate {
    private var _key as String;
    private var _parent as WatchUi.MenuItem;

    function initialize(key as String, parent as WatchUi.MenuItem) {
        Menu2InputDelegate.initialize();
        _key = key;
        _parent = parent;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var value = item.getId() as Number;
        Application.Storage.setValue(_key, value);
        _parent.setSubLabel(Settings.label(_key, value));
        Reminders.schedule();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
