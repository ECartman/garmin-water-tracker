import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Simple drawn icons for the settings menu.
class MenuIcon extends WatchUi.Drawable {
    private var _kind as Symbol;

    function initialize(kind as Symbol) {
        Drawable.initialize({});
        _kind = kind;
    }

    function draw(dc as Graphics.Dc) as Void {
        var x = dc.getWidth() / 2;
        var y = dc.getHeight() / 2;
        dc.setAntiAlias(true);
        dc.setColor(0x3DB2FF, Graphics.COLOR_TRANSPARENT);
        if (_kind == :goal) {
            dc.fillCircle(x, y + 6, 13);
            dc.fillPolygon([[x, y - 20], [x - 12, y + 1], [x + 12, y + 1]] as Array<Graphics.Point2D>);
        } else if (_kind == :reminders) {
            dc.fillCircle(x, y - 4, 12);
            dc.fillRectangle(x - 12, y - 4, 24, 14);
            dc.fillRoundedRectangle(x - 17, y + 8, 34, 5, 2);
            dc.fillCircle(x, y + 16, 4);
        } else if (_kind == :logs) {
            dc.fillRoundedRectangle(x - 14, y - 18, 28, 36, 4);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            for (var i = -1; i <= 1; i++) {
                dc.fillRectangle(x - 8, y + i * 9 - 1, 16, 3);
            }
        } else if (_kind == :about) {
            dc.fillCircle(x, y, 18);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y - 9, 3);
            dc.fillRoundedRectangle(x - 3, y - 3, 6, 14, 2);
        } else {
            dc.fillCircle(x - 9, y + 3, 9);
            dc.fillCircle(x + 1, y - 4, 12);
            dc.fillCircle(x + 12, y + 4, 8);
            dc.fillRectangle(x - 9, y + 3, 21, 9);
        }
    }
}

module Settings {
    function label(key as String, value as Number) as String {
        if (key.equals(WaterStore.GOAL)) {
            return value + " ml";
        }
        if (key.equals(WaterStore.INTERVAL_MINUTES)) {
            return value < 60 ? value + " min" : value == 60 ? "1 hour"
                : (value % 60 == 0 ? (value / 60).toString() : (value / 60.0).format("%.1f")) + " hours";
        }
        if (System.getDeviceSettings().is24Hour) {
            return value + ":00";
        }
        return (value % 12 == 0 ? 12 : value % 12) + (value < 12 ? " AM" : " PM");
    }

    function reminderSummary() as String {
        var minutes = WaterStore.intervalMinutes();
        return !WaterStore.remindersOn() ? "Off"
            : minutes == 60 ? "Every hour" : "Every " + label(WaterStore.INTERVAL_MINUTES, minutes);
    }

    function open() as Void {
        var menu = new WatchUi.Menu2({ :title => "Settings" });
        addIcon(menu, "Daily goal", label(WaterStore.GOAL, WaterStore.baseGoal()), WaterStore.GOAL, :goal);
        addIcon(menu, "Reminders", reminderSummary(), :reminders, :reminders);
        if (Tokens.paired()) {
            addIcon(menu, "Garmin sync", Tokens.rejected() ? "Login rejected" : "On", :disconnect, :sync);
        } else if (Tokens.needsCode()) {
            addIcon(menu, "Garmin sync", "Enter code", :pair, :sync);
        }
        addIcon(menu, "Logs", Log.enabled() ? "On" : "Off", :logs, :logs);
        addIcon(menu, "About", About.VERSION, :about, :about);
        WatchUi.pushView(menu, new SettingsDelegate(null), WatchUi.SLIDE_LEFT);
    }

    function addIcon(menu as WatchUi.Menu2, title as String, detail as String, id as Object, icon as Symbol) as Void {
        menu.addItem(new WatchUi.IconMenuItem(title, detail, id, new MenuIcon(icon), null));
    }

    function openReminders(parent as WatchUi.MenuItem) as Void {
        var menu = new WatchUi.Menu2({ :title => "Reminders" });
        menu.addItem(new WatchUi.ToggleMenuItem("Reminders", { :enabled => "On", :disabled => "Off" },
            WaterStore.REMINDERS_ON, WaterStore.remindersOn(), null));
        addItem(menu, "Remind every", WaterStore.INTERVAL_MINUTES, WaterStore.intervalMinutes());
        addItem(menu, "First", WaterStore.START_HOUR, WaterStore.startHour());
        addItem(menu, "Last", WaterStore.END_HOUR, WaterStore.endHour());
        WatchUi.pushView(menu, new SettingsDelegate(parent), WatchUi.SLIDE_LEFT);
    }

    function addItem(menu as WatchUi.Menu2, title as String, key as String, value as Number) as Void {
        menu.addItem(new WatchUi.MenuItem(title, label(key, value), key, null));
    }

    function choices(key as String) as Array<Number> {
        if (key.equals(WaterStore.INTERVAL_MINUTES)) {
            return [30, 45, 60, 90, 120, 180, 240] as Array<Number>;
        }
        var first = WaterStore.MIN_GOAL;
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
        // A goal set in Garmin Connect can fall between the steps or above them.
        var now = current(key);
        for (var value = first; value <= last; value += step) {
            values.add(value);
            if (now > value && (now < value + step || value == last)) {
                values.add(now);
            }
        }
        return values;
    }

    function current(key as String) as Number {
        return key.equals(WaterStore.GOAL) ? WaterStore.baseGoal()
            : key.equals(WaterStore.INTERVAL_MINUTES) ? WaterStore.intervalMinutes()
            : key.equals(WaterStore.START_HOUR) ? WaterStore.startHour() : WaterStore.endHour();
    }

    function choose(key as String, item as WatchUi.MenuItem, summary as WatchUi.MenuItem?) as Void {
        var menu = new WatchUi.Menu2({ :title => item.getLabel() });
        var values = choices(key);
        for (var i = 0; i < values.size(); i++) {
            var selected = values[i] == current(key);
            menu.addItem(new WatchUi.MenuItem(label(key, values[i]), selected ? "Current" : null, values[i], null));
            if (values[i] <= current(key)) {
                menu.setFocus(i);
            }
        }
        WatchUi.pushView(menu, new ChoiceDelegate(key, item, summary), WatchUi.SLIDE_LEFT);
    }
}

class SettingsDelegate extends WatchUi.Menu2InputDelegate {
    // The "Reminders" line of the menu above, when this is the reminders menu.
    private var _summary as WatchUi.MenuItem?;

    function initialize(summary as WatchUi.MenuItem?) {
        Menu2InputDelegate.initialize();
        _summary = summary;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :reminders) {
            Settings.openReminders(item);
        } else if (id == :logs) {
            Log.open(item);
        } else if (id == :about) {
            About.open();
        } else if (id == :pair) {
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            Pairing.open();
        } else if (id == :disconnect) {
            WatchUi.pushView(new WatchUi.Confirmation("Stop syncing to Garmin?"), new DisconnectDelegate(), WatchUi.SLIDE_LEFT);
        } else if (item instanceof WatchUi.ToggleMenuItem) {
            Application.Storage.setValue(id as String, item.isEnabled());
            Reminders.schedule();
            if (_summary != null) {
                _summary.setSubLabel(Settings.reminderSummary());
            }
        } else {
            Settings.choose(id as String, item, _summary);
        }
    }
}

class DisconnectDelegate extends WatchUi.ConfirmationDelegate {
    function initialize() {
        ConfirmationDelegate.initialize();
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            Tokens.forget();
            getSyncer().reset();
            // The system closes the question itself; this closes the settings menu under it.
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
        }
        return true;
    }
}

class ChoiceDelegate extends WatchUi.Menu2InputDelegate {
    private var _key as String;
    private var _parent as WatchUi.MenuItem;
    private var _summary as WatchUi.MenuItem?;

    function initialize(key as String, parent as WatchUi.MenuItem, summary as WatchUi.MenuItem?) {
        Menu2InputDelegate.initialize();
        _key = key;
        _parent = parent;
        _summary = summary;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var value = item.getId() as Number;
        var changed = value != Settings.current(_key);
        Application.Storage.setValue(_key, value);
        if (changed && _key.equals(WaterStore.GOAL)) {
            getSyncer().goalChanged();
        }
        _parent.setSubLabel(Settings.label(_key, value));
        if (_summary != null) {
            _summary.setSubLabel(Settings.reminderSummary());
        }
        Reminders.schedule();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
