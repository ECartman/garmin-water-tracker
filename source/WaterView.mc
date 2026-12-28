import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

module Drinks {
    function add(amount as Number) as Void {
        WaterStore.addDrink(amount);
        changed();
        getSyncer().queue(amount);
    }

    function undo() as Void {
        var amount = WaterStore.undo();
        if (amount != 0) {
            changed();
            getSyncer().queue(-amount);
        }
    }

    function changed() as Void {
        Reminders.schedule();
        Attention.vibrate([new Attention.VibeProfile(50, 100)] as Array<Attention.VibeProfile>);
        WatchUi.requestUpdate();
    }
}

class WaterView extends WatchUi.View {
    private const BLUE = 0x2AA8FF;
    private const GREEN = 0x35D07F;
    private const CENTERED = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    private var _timer as Timer.Timer = new Timer.Timer();

    function initialize() {
        View.initialize();
    }

    function onShow() as Void {
        // Redraw every minute so the total clears at midnight while the app is open.
        _timer.start(method(:refresh), 60000, true);
    }

    function onHide() as Void {
        _timer.stop();
    }

    function refresh() as Void {
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var total = WaterStore.total();
        var goal = WaterStore.goal();
        var accent = total >= goal ? GREEN : BLUE;
        dc.setAntiAlias(true);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        dc.setPenWidth(16);
        dc.setColor(0x222222, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(227, 227, 214);
        dc.setColor(accent, Graphics.COLOR_TRANSPARENT);
        if (total >= goal) {
            dc.drawCircle(227, 227, 214);
        } else if (total > 0) {
            var degrees = 360 * total / goal;
            dc.drawArc(227, 227, 214, Graphics.ARC_CLOCKWISE, 90, (450 - (degrees < 1 ? 1 : degrees)) % 360);
        }

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(227, 115, Graphics.FONT_NUMBER_MEDIUM, total.toString(), CENTERED);
        dc.setColor(0xAAAAAA, Graphics.COLOR_TRANSPARENT);
        dc.drawText(227, 188, Graphics.FONT_XTINY, total >= goal ? "Goal reached!" : "of " + goal + " ml", CENTERED);

        var status = syncText();
        dc.drawText(227, 52, Graphics.FONT_XTINY, status, CENTERED);

        drawButton(dc, 105, 285, 50, "+150");
        drawButton(dc, 227, 285, 60, "+250");
        drawButton(dc, 349, 285, 50, "+500");
        if (total > 0) {
            dc.setColor(0x333333, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(167, 368, 120, 46, 23);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(227, 391, Graphics.FONT_XTINY, "Undo", CENTERED);
        }
    }

    private function syncText() as String {
        if (Tokens.needsCode()) {
            return "Tap to pair";
        }
        if (!Tokens.paired()) {
            return "";
        }
        var state = getSyncer().state;
        return state == Syncer.IDLE ? "Synced" : state == Syncer.BUSY ? "Syncing"
            : state == Syncer.SIGN_IN ? "Sign in again" : "Not synced";
    }

    private function drawButton(dc as Graphics.Dc, x as Number, y as Number, radius as Number, label as String) as Void {
        dc.setColor(0x0B4F80, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, radius);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_XTINY, label, CENTERED);
    }
}

class WaterDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onTap(event as WatchUi.ClickEvent) as Boolean {
        var point = event.getCoordinates();
        if (point[1] >= 220 && point[1] <= 350) {
            Drinks.add(point[0] < 161 ? 150 : (point[0] < 293 ? 250 : 500));
        } else if (point[1] > 355) {
            Drinks.undo();
        } else if (point[1] < 90 && Tokens.needsCode()) {
            Pairing.open();
        } else if (point[1] < 90) {
            getSyncer().start();
        }
        return true;
    }

    function onKey(event as WatchUi.KeyEvent) as Boolean {
        if (event.getKey() == WatchUi.KEY_ENTER) {
            Drinks.add(250);
            return true;
        }
        return false;
    }

    function onMenu() as Boolean {
        Settings.open();
        return true;
    }

    function onNextPage() as Boolean {
        Settings.open();
        return true;
    }
}
