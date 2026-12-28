import Toybox.Attention;
import Toybox.Background;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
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
    const TOOL_Y = 388;
    const UNDO_X = 130;
    const SETTINGS_X = 324;
    // Touches between the two tools hit the reminder countdown, which does nothing.
    const TOOL_REACH = 46;
}

module NextReminder {
    //! Minutes until today's next reminder, or the clock time when it is tomorrow.
    function text(next as Number?, now as Number, midnight as Number, startHour as Number) as String {
        if (next == null) {
            return "Off";
        }
        if (next >= midnight + Reminders.DAY) {
            return Settings.label(WaterStore.START_HOUR, startHour);
        }
        return next <= now ? "Now" : (next - now + 59) / 60 + " min";
    }

    function registered() as Number? {
        var time = WaterStore.remindersOn() ? Background.getTemporalEventRegisteredTime() : null;
        return time instanceof Time.Moment ? time.value() : null;
    }
}

//! Water that fills the round screen as the day's total grows.
//! Each frame moves on from the last one, so another drink extends the pour instead of restarting it.
class WaterLevel extends WatchUi.Drawable {
    // Right of the total, so the stream never runs behind the number.
    private const STREAM_X = 345;
    // Screen heights of stream per second.
    private const FALL_SPEED = 3.8;
    // The stream is cut when this little is left to rise.
    private const LAST_PART = 0.02;

    // Animated by the system only to get a new frame.
    var tick as Float = 0.0;
    var level as Float = 0.0;
    var pouring as Boolean = false;
    //! Where the stream starts and ends: 0 is the top of the screen, 1 is the water.
    var streamTop as Float = 1.0;
    var streamEnd as Float = 1.0;
    // What is left of a stream that was cut just before the next drink.
    private var _restTop as Float = 1.0;
    private var _target as Float = -1.0;
    private var _energy as Float = 0.0;
    private var _phase as Float = 0.0;
    private var _time as Float = 0.0;
    private var _lastFrame as Number = 0;
    private var _running as Boolean = false;

    function initialize() {
        Drawable.initialize({ :identifier => "water" });
    }

    function moveTo(target as Float) as Void {
        if (target == _target) {
            return;
        }
        var firstTime = _target < 0;
        _target = target;
        if (firstTime || target < level) {
            pouring = false;
        } else if (!pouring) {
            pouring = true;
            _restTop = streamTop;
            streamTop = 0.0;
            streamEnd = 0.0;
        }
        wake();
    }

    //! Also called when the screen comes back, because hidden screens get no frames.
    function wake() as Void {
        if (!settled() && (!_running || System.getTimer() - _lastFrame > 1500)) {
            _lastFrame = System.getTimer();
            nextSecond();
        }
    }

    function nextSecond() as Void {
        _running = !settled();
        if (_running) {
            WatchUi.animate(self, :tick, WatchUi.ANIM_TYPE_LINEAR, 0.0, 1.0, 1.0, method(:nextSecond));
        }
    }

    function settled() as Boolean {
        return level == _target && streamTop >= 1.0 && _restTop >= 1.0 && _energy == 0.0;
    }

    function step(seconds as Float) as Void {
        _time += seconds;
        if (pouring && streamEnd < 1.0) {
            streamEnd = least(1.0, streamEnd + FALL_SPEED * seconds);
        }
        if (_restTop < 1.0) {
            _restTop = least(1.0, _restTop + FALL_SPEED * seconds);
        }
        var left = _target - level;
        if (left != 0.0 && (!pouring || streamEnd >= 1.0)) {
            var size = left.abs();
            var speed = least(pouring ? 0.45 : 0.8, size * 2.2);
            var move = (speed < 0.06 ? 0.06 : speed) * seconds;
            level = move >= size ? _target : level + (left > 0 ? move : -move);
            _energy = least(1.0, _energy + 5 * seconds);
        } else if (streamTop >= 1.0) {
            _energy = _energy < 0.03 ? 0.0 : _energy * (1 - least(1.0, 3 * seconds));
        }
        if (_target - level <= LAST_PART) {
            pouring = false;
        }
        if (!pouring && streamTop < 1.0) {
            streamEnd = least(1.0, streamEnd + FALL_SPEED * seconds);
            streamTop = least(1.0, streamTop + FALL_SPEED * seconds);
        }
        _phase += 8 * _energy * seconds;
    }

    private function least(a as Float, b as Float) as Float {
        return a < b ? a : b;
    }

    function draw(dc as Graphics.Dc) as Void {
        var now = System.getTimer();
        if (!settled()) {
            step(least(0.1, (now - _lastFrame) / 1000.0));
        }
        _lastFrame = now;

        var full = level >= 1.0;
        var size = dc.getWidth();
        var surface = full ? -20.0 : size * (1.0 - level);
        if (!full) {
            drawStream(dc, surface, streamTop, streamEnd);
            drawStream(dc, surface, _restTop, 1.0);
        }
        if (level <= 0.0) {
            return;
        }
        dc.setColor(full ? 0x0B5C48 : 0x0B4A85, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(wave(size, surface, size));
        if (!full) {
            dc.setColor(0x1B6DB0, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(wave(size, surface, null));
            if (streamTop < 1.0 && streamEnd >= 1.0) {
                drawSplash(dc, surface);
            }
        }
    }

    private function drawStream(dc as Graphics.Dc, surface as Float, from as Float, to as Float) as Void {
        if (from >= to) {
            return;
        }
        var length = surface + 12;
        dc.setColor(0x2F8FDB, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(stream(from * length, to * length, 9.0));
        dc.setColor(0x7CCBFA, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(stream(from * length, to * length, 3.0));
    }

    private function stream(top as Float, end as Float, width as Float) as Array<Graphics.Point2D> {
        var points = [] as Array<Graphics.Point2D>;
        for (var i = 0; i <= 8; i++) {
            points.add([STREAM_X - width + sway(i), top + (end - top) * i / 8] as Graphics.Point2D);
        }
        for (var i = 8; i >= 0; i--) {
            points.add([STREAM_X + width + sway(i), top + (end - top) * i / 8] as Graphics.Point2D);
        }
        return points;
    }

    private function sway(i as Number) as Float {
        return (3 * Math.sin(i * 0.9 - _time * 18)).toFloat();
    }

    // Drops that jump out of the water where the stream lands.
    private function drawSplash(dc as Graphics.Dc, surface as Float) as Void {
        dc.setColor(0x7CCBFA, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 6; i++) {
            var age = _time * 3.2 + i * 0.37;
            age -= age.toNumber();
            var side = (i % 2 == 0 ? 1 : -1) * (14 + i * 5);
            dc.fillCircle(STREAM_X + side * (0.4 + age), surface - (24 + i * 3) * 4 * age * (1 - age), 4 - (3 * age).toNumber());
        }
    }

    // With a bottom this is the body of water; without one it is a thin line on the surface.
    private function wave(size as Number, surface as Float, bottom as Number?) as Array<Graphics.Point2D> {
        var points = [] as Array<Graphics.Point2D>;
        // The waves run and are higher while the water moves, then calm down.
        var height = 7 + 8 * _energy;
        for (var i = 0; i <= 20; i++) {
            points.add([size * i / 20, surface + height * Math.sin(i * 0.63 + _phase)] as Graphics.Point2D);
        }
        for (var i = 20; i >= 0; i--) {
            points.add([size * i / 20, bottom != null ? bottom : surface + 5 + height * Math.sin(i * 0.63 + _phase)] as Graphics.Point2D);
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
        // Keeps the countdown right and clears the total at midnight while the app is open.
        _timer.start(method(:refresh), 20000, true);
        _water.wake();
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
        drawNextReminder(dc);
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

    private function drawNextReminder(dc as Graphics.Dc) as Void {
        var x = Layout.CENTER;
        var y = 380;
        dc.setColor(SOFT, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y - 4, 7);
        dc.fillRectangle(x - 7, y - 4, 15, 8);
        dc.fillRoundedRectangle(x - 11, y + 3, 23, 3, 1);
        dc.fillCircle(x, y + 8, 3);
        dc.drawText(x, 409, Graphics.FONT_XTINY, NextReminder.text(NextReminder.registered(), Time.now().value(),
            Time.today().value(), WaterStore.startHour()), CENTERED);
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
        } else if (y > 356 && (x - Layout.UNDO_X).abs() <= Layout.TOOL_REACH) {
            Drinks.undo();
        } else if (y > 356 && (x - Layout.SETTINGS_X).abs() <= Layout.TOOL_REACH) {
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
