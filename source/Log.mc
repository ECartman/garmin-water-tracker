import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Speeds, sync results and error codes for finding problems. Off unless the user turns it on.
//! Never add a login, a token, the pairing code or an amount of water.
module Log {
    const ENABLED = "logsOn";
    const LINES = "logLines";
    const MAX_LINES = 60;

    var _on as Boolean?;
    var _waiting as Array<String> = [] as Array<String>;

    function enabled() as Boolean {
        if (_on == null) {
            _on = Application.Storage.getValue(ENABLED) != null;
        }
        return _on as Boolean;
    }

    //! Both changes are logged, so a file that is read later shows if it was still being written.
    function enable(on as Boolean) as Void {
        if (on) {
            Application.Storage.setValue(ENABLED, true);
            _on = true;
            add("LOGS ON " + stamp());
            flush();
        } else {
            add("LOGS OFF " + stamp());
            flush();
            Application.Storage.deleteValue(ENABLED);
            _on = false;
        }
    }

    //! The date and the version, for lines that must make sense on their own.
    function stamp() as String {
        var day = WaterStore.today();
        return Lang.format("$1$-$2$-$3$ v$4$ b$5$", [day / 10000, (day / 100 % 100).format("%02d"), (day % 100).format("%02d"),
            About.VERSION, About.BUILD]);
    }

    //! Kept in memory until flush, because saving would disturb the animation.
    function add(text as String) as Void {
        if (enabled()) {
            var clock = System.getClockTime();
            _waiting.add(clock.hour.format("%02d") + ":" + clock.min.format("%02d") + ":" + clock.sec.format("%02d") + " " + text);
        }
    }

    function flush() as Void {
        if (_waiting.size() == 0) {
            return;
        }
        var all = lines();
        for (var i = 0; i < _waiting.size(); i++) {
            // Goes to GARMIN/Apps/LOGS/WaterTracker.TXT when that file exists on the watch.
            System.println(_waiting[i]);
            all.add(_waiting[i]);
        }
        _waiting = [] as Array<String>;
        if (all.size() > MAX_LINES) {
            all = all.slice(all.size() - MAX_LINES, null);
        }
        Application.Storage.setValue(LINES, all as Array<Application.Storage.ValueType>);
    }

    function lines() as Array<String> {
        var saved = Application.Storage.getValue(LINES);
        return saved instanceof Array ? saved as Array<String> : [] as Array<String>;
    }

    function clear() as Void {
        _waiting = [] as Array<String>;
        Application.Storage.deleteValue(LINES);
        if (enabled()) {
            // Only for the file, which keeps its older lines.
            System.println("LOGS CLEARED on the watch " + stamp());
        }
    }

    function countText() as String {
        var count = lines().size();
        return count == 0 ? "Empty" : count == 1 ? "1 line" : count + " lines";
    }

    function open(parent as WatchUi.MenuItem) as Void {
        flush();
        var menu = new WatchUi.Menu2({ :title => "Logs" });
        menu.addItem(new WatchUi.ToggleMenuItem("Save logs", { :enabled => "On", :disabled => "Off" }, :save, enabled(), null));
        var view = new WatchUi.MenuItem("View logs", countText(), :view, null);
        menu.addItem(view);
        menu.addItem(new WatchUi.MenuItem("Clear log view", null, :clear, null));
        WatchUi.pushView(menu, new LogsDelegate(parent, view), WatchUi.SLIDE_LEFT);
    }

    function openLines() as Void {
        var menu = new WatchUi.Menu2({ :title => "Newest first" });
        var all = lines();
        for (var i = all.size() - 1; i >= 0; i--) {
            // The time is the title and the message is the smaller line under it.
            menu.addItem(new WatchUi.MenuItem(all[i].substring(0, 8) as String, all[i].substring(9, all[i].length()), i, null));
        }
        WatchUi.pushView(menu, new WatchUi.Menu2InputDelegate(), WatchUi.SLIDE_LEFT);
    }
}

class LogsDelegate extends WatchUi.Menu2InputDelegate {
    private var _parent as WatchUi.MenuItem;
    private var _view as WatchUi.MenuItem;

    function initialize(parent as WatchUi.MenuItem, view as WatchUi.MenuItem) {
        Menu2InputDelegate.initialize();
        _parent = parent;
        _view = view;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (item instanceof WatchUi.ToggleMenuItem) {
            Log.enable(item.isEnabled());
            _view.setSubLabel(Log.countText());
            _parent.setSubLabel(item.isEnabled() ? "On" : "Off");
        } else if (item.getId() == :clear) {
            WatchUi.pushView(new WatchUi.Confirmation("Clear log view?"), new ClearLogsDelegate(_view), WatchUi.SLIDE_LEFT);
        } else if (Log.lines().size() > 0) {
            Log.openLines();
        }
    }
}

class ClearLogsDelegate extends WatchUi.ConfirmationDelegate {
    private var _view as WatchUi.MenuItem;

    function initialize(view as WatchUi.MenuItem) {
        ConfirmationDelegate.initialize();
        _view = view;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            Log.clear();
            _view.setSubLabel(Log.countText());
        }
        return true;
    }
}
