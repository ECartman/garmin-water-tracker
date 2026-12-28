import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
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

//! Shared by drawing and touch handling, so the buttons are always where they look.
module Layout {
    const CENTER = 227;
    const AMOUNTS = [250, 500, 750] as Array<Number>;
    const BUTTON_X = [101, 227, 353] as Array<Number>;
    const BUTTON_Y = [276, 296, 276] as Array<Number>;
    const GLASS_LEVEL = [0.26, 0.62, 0.86] as Array<Float>;
    // Keeps each number clear of the water line in its glass.
    const LABEL_OFFSET = [-9, 19, 6] as Array<Number>;
    // Glass measurements, from its middle.
    const GLASS_HALF_HEIGHT = 56;
    const GLASS_TOP = 54;
    const GLASS_BOTTOM = 43;
    const GLASS_RIM = 9;
    const TOOL_Y = 402;
    const UNDO_X = 180;
    const SETTINGS_X = 274;
}

//! Water that fills the round screen as the day's total grows.
class WaterLevel extends WatchUi.Drawable {
    var level as Float = 0.0;
    private var _target as Float = 0.0;

    function initialize() {
        Drawable.initialize({ :identifier => "water" });
    }

    function moveTo(target as Float) as Void {
        if (target != _target) {
            _target = target;
            WatchUi.animate(self, :level, WatchUi.ANIM_TYPE_EASE_OUT, level, target, 0.6, null);
        }
    }

    function draw(dc as Graphics.Dc) as Void {
        if (level <= 0.0) {
            return;
        }
        var full = level >= 1.0;
        var size = dc.getWidth();
        var surface = full ? -20.0 : size * (1.0 - level);
        dc.setColor(full ? 0x0B5C48 : 0x0B4A85, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(wave(size, surface, size));
        if (!full) {
            dc.setColor(0x1B6DB0, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(wave(size, surface, null));
        }
    }

    // With a bottom this is the body of water; without one it is a thin line on the surface.
    private function wave(size as Number, surface as Float, bottom as Number?) as Array<Graphics.Point2D> {
        var points = [] as Array<Graphics.Point2D>;
        for (var i = 0; i <= 20; i++) {
            points.add([size * i / 20, surface + 7 * Math.sin(i * 0.63)] as Graphics.Point2D);
        }
        for (var i = 20; i >= 0; i--) {
            points.add([size * i / 20, bottom != null ? bottom : surface + 5 + 7 * Math.sin(i * 0.63)] as Graphics.Point2D);
        }
        return points;
    }
}

class WaterView extends WatchUi.View {
    private const CENTERED = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    private const SOFT = 0xD5E6F5;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _promptTimer as Timer.Timer = new Timer.Timer();
    private var _water as WaterLevel = new WaterLevel();

    function initialize() {
        View.initialize();
    }

    function onShow() as Void {
        // Redraw every minute so the total clears at midnight while the app is open.
        _timer.start(method(:refresh), 60000, true);
    }

    function onHide() as Void {
        _timer.stop();
        _promptTimer.stop();
    }

    function openPrompt() as Void {
        if (getSyncer().promptDue) {
            LoginPrompt.open();
        }
    }

    function refresh() as Void {
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var total = WaterStore.total();
        var goal = WaterStore.goal();
        dc.setAntiAlias(true);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        _water.moveTo(total >= goal ? 1.0 : total.toFloat() / goal);
        _water.draw(dc);

        drawStatus(dc);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(Layout.CENTER, 118, Graphics.FONT_NUMBER_MEDIUM, total.toString(), CENTERED);
        dc.setColor(SOFT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(Layout.CENTER, 186, Graphics.FONT_XTINY, total >= goal ? "Goal reached!" : "of " + goal + " ml", CENTERED);

        for (var i = 0; i < Layout.AMOUNTS.size(); i++) {
            var x = Layout.BUTTON_X[i];
            var y = Layout.BUTTON_Y[i];
            drawGlass(dc, x, y, Layout.GLASS_LEVEL[i]);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y + Layout.LABEL_OFFSET[i], Graphics.FONT_TINY, "+" + Layout.AMOUNTS[i], CENTERED);
        }
        drawTools(dc, total > 0);
        if (getSyncer().promptDue && !Tokens.needsCode()) {
            // A new screen cannot be opened while this one is being drawn.
            _promptTimer.start(method(:openPrompt), 50, false);
        }
    }

    private function drawGlass(dc as Graphics.Dc, x as Number, y as Number, level as Float) as Void {
        var top = y - Layout.GLASS_HALF_HEIGHT;
        var bottom = y + Layout.GLASS_HALF_HEIGHT;
        dc.setFill(Graphics.createColor(45, 255, 255, 255));
        dc.fillPolygon(glassShape(x, y, 1.0));
        dc.setFill(Graphics.createColor(150, 45, 150, 235));
        dc.fillPolygon(glassShape(x, y, level));

        var half = glassHalfWidth(level);
        dc.setFill(Graphics.createColor(230, 125, 205, 250));
        dc.fillEllipse(x, bottom - 2 * Layout.GLASS_HALF_HEIGHT * level, half - 1, Layout.GLASS_RIM * half / Layout.GLASS_TOP - 2);

        dc.setPenWidth(3);
        dc.setStroke(Graphics.createColor(200, 225, 243, 255));
        dc.drawEllipse(x, top, Layout.GLASS_TOP, Layout.GLASS_RIM);
        var base = Layout.GLASS_BOTTOM;
        dc.drawLine(x - Layout.GLASS_TOP, top, x - base - 1, bottom - 10);
        dc.drawLine(x + Layout.GLASS_TOP, top, x + base + 1, bottom - 10);
        dc.drawArc(x - base + 10, bottom - 11, 11, Graphics.ARC_COUNTER_CLOCKWISE, 180, 270);
        dc.drawArc(x + base - 10, bottom - 11, 11, Graphics.ARC_COUNTER_CLOCKWISE, 270, 360);
        dc.drawLine(x - base + 10, bottom, x + base - 10, bottom);
    }

    private function glassHalfWidth(level as Float) as Float {
        return Layout.GLASS_BOTTOM + (Layout.GLASS_TOP - Layout.GLASS_BOTTOM) * level;
    }

    // The inside of the glass, from its rounded bottom up to the level.
    private function glassShape(x as Number, y as Number, level as Float) as Array<Graphics.Point2D> {
        var bottom = y + Layout.GLASS_HALF_HEIGHT;
        var top = bottom - 2 * Layout.GLASS_HALF_HEIGHT * level;
        var half = glassHalfWidth(level);
        var base = Layout.GLASS_BOTTOM;
        return [[x - half, top], [x + half, top], [x + base + 1, bottom - 10], [x + base - 3, bottom - 3], [x + base - 11, bottom],
            [x - base + 11, bottom], [x - base + 3, bottom - 3], [x - base - 1, bottom - 10]] as Array<Graphics.Point2D>;
    }

    private function drawStatus(dc as Graphics.Dc) as Void {
        var text = "";
        var color = 0xFFC14D;
        if (Tokens.needsCode()) {
            text = "Tap to pair";
        } else if (Tokens.paired()) {
            var state = getSyncer().state;
            if (state == Syncer.SIGN_IN) {
                text = "Sign in again";
            } else if (state == Syncer.WAITING) {
                text = getSyncer().offline ? "No connection" : "Not synced";
            } else {
                text = state == Syncer.BUSY ? "Syncing" : "Synced";
                color = SOFT;
            }
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(Layout.CENTER, 48, Graphics.FONT_XTINY, text, CENTERED);
    }

    private function drawTools(dc as Graphics.Dc, canUndo as Boolean) as Void {
        var y = Layout.TOOL_Y;
        dc.setColor(0x14283A, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(Layout.UNDO_X, y, 32);
        dc.fillCircle(Layout.SETTINGS_X, y, 32);

        dc.setPenWidth(4);
        dc.setColor(canUndo ? Graphics.COLOR_WHITE : 0x5A6B7A, Graphics.COLOR_TRANSPARENT);
        var x = Layout.UNDO_X;
        dc.drawArc(x, y + 1, 12, Graphics.ARC_CLOCKWISE, 150, 220);
        dc.fillPolygon([[x - 19, y - 13], [x - 17, y + 3], [x - 3, y - 5]] as Array<Graphics.Point2D>);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        x = Layout.SETTINGS_X;
        for (var i = -1; i <= 1; i++) {
            dc.drawLine(x - 14, y + i * 10, x + 14, y + i * 10);
            dc.fillCircle(x + (i == 0 ? 6 : -5), y + i * 10, 5);
        }
    }
}

class WaterDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onTap(event as WatchUi.ClickEvent) as Boolean {
        var point = event.getCoordinates();
        var x = point[0];
        var y = point[1];
        if (y >= 212 && y <= 356) {
            Drinks.add(Layout.AMOUNTS[x < 164 ? 0 : (x < 290 ? 1 : 2)]);
        } else if (y > 356 && x < Layout.CENTER) {
            Drinks.undo();
        } else if (y > 356) {
            Settings.open();
        } else if (y < 90 && Tokens.needsCode()) {
            Pairing.open();
        } else if (y < 90 && getSyncer().state == Syncer.SIGN_IN) {
            LoginPrompt.open();
        } else if (y < 90) {
            getSyncer().start();
        }
        return true;
    }

    function onKey(event as WatchUi.KeyEvent) as Boolean {
        if (event.getKey() == WatchUi.KEY_ENTER) {
            Drinks.add(Layout.AMOUNTS[0]);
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
