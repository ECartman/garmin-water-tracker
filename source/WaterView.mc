import Toybox.Application;
import Toybox.Attention;
import Toybox.Background;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

//! The values on the main screen are read again only after a change, not for every frame.
module Screen {
    var stale as Boolean = true;
    // The water is moving, so slow work should wait.
    var moving as Boolean = false;
    // The next reminder must be set again, once the water is calm.
    var reminderDue as Boolean = false;

    function setReminder() as Void {
        if (reminderDue) {
            reminderDue = false;
            Reminders.schedule();
            changed();
        }
    }

    function changed() as Void {
        stale = true;
        WatchUi.requestUpdate();
    }
}

//! How fast the last water animation ran on this watch.
module Speed {
    var frames as Number = 0;
    var total as Number = 0;
    var slowest as Number = 0;
    // Milliseconds after the start of the animation.
    var slowestAt as Number = 0;

    function reset() as Void {
        frames = 0;
        total = 0;
        slowest = 0;
    }

    function add(milliseconds as Number) as Void {
        frames++;
        total += milliseconds;
        if (milliseconds > slowest) {
            slowest = milliseconds;
            slowestAt = total;
        }
    }

    function text() as String {
        return total == 0 ? "" : (frames * 1000.0 / total).format("%d") + " fps, max " + slowest + " at " + (slowestAt / 1000.0).format("%.1f") + "s";
    }
}

module Drinks {
    function add(amount as Number) as Void {
        WaterStore.addDrink(amount);
        getSyncer().queue(amount);
        changed();
    }

    function undo() as Void {
        var amount = WaterStore.undo();
        if (amount != 0) {
            getSyncer().queue(-amount);
            changed();
        }
    }

    function changed() as Void {
        WaterStore.commit();
        Screen.reminderDue = true;
        Attention.vibrate([new Attention.VibeProfile(50, 100)] as Array<Attention.VibeProfile>);
        Screen.changed();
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
    // Corner of the picture that holds the glasses and the tools.
    const BUTTONS_X = 42;
    const BUTTONS_Y = 206;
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
    // The pictures come from tools/render_water.py: a loop of the moving surface, and the water below it.
    private const FRAMES = [
        Rez.Drawables.Surface00, Rez.Drawables.Surface01, Rez.Drawables.Surface02, Rez.Drawables.Surface03,
        Rez.Drawables.Surface04, Rez.Drawables.Surface05, Rez.Drawables.Surface06, Rez.Drawables.Surface07,
        Rez.Drawables.Surface08, Rez.Drawables.Surface09, Rez.Drawables.Surface10, Rez.Drawables.Surface11,
        Rez.Drawables.Surface12, Rez.Drawables.Surface13, Rez.Drawables.Surface14, Rez.Drawables.Surface15
    ] as Array<ResourceId>;
    private const FRAMES_PER_SECOND = 13;
    private const STREAM_PARTS = 8;
    // Rows of the surface picture above the front water line.
    private const SURFACE_ROWS = 52;
    // The stream lands in the middle of the surface, not at its front.
    private const LANDING = 24;

    var level as Float = 0.0;
    var pouring as Boolean = false;
    //! Where the stream starts and ends: 0 is the top of the screen, 1 is the water.
    var streamTop as Float = 1.0;
    var streamEnd as Float = 1.0;
    // What is left of a stream that was cut just before the next drink.
    private var _restTop as Float = 1.0;
    private var _target as Float = -1.0;
    private var _energy as Float = 0.0;
    private var _frame as Float = 0.0;
    private var _pictures as Array<Graphics.BitmapType> = [] as Array<Graphics.BitmapType>;
    private var _body as Graphics.BitmapType?;
    private var _time as Float = 0.0;
    private var _lastFrame as Number = 0;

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
        if (!settled() && (!Screen.moving || System.getTimer() - _lastFrame > 1500)) {
            _lastFrame = System.getTimer();
            Speed.reset();
        }
        Screen.moving = !settled();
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
        _frame += FRAMES_PER_SECOND * _energy * seconds;
        if (_frame >= 16) {
            _frame -= 16;
        }
    }

    private function least(a as Float, b as Float) as Float {
        return a < b ? a : b;
    }

    function draw(dc as Graphics.Dc) as Void {
        var now = System.getTimer();
        if (!settled()) {
            Speed.add(now - _lastFrame);
            // Slow frames must not turn into slow motion.
            var left = least(0.6, (now - _lastFrame) / 1000.0);
            while (left > 0.0) {
                step(least(0.06, left));
                left -= 0.06;
            }
        }
        _lastFrame = now;
        if (Screen.moving && settled()) {
            Log.add("pour " + Speed.text());
        }
        Screen.moving = !settled();

        var full = level >= 1.0;
        var size = dc.getWidth();
        var surface = full ? -20.0 : size * (1.0 - level);
        // Only the air is cleared; the water covers the rest.
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.fillRectangle(0, 0, size, level > 0.0 ? surface : size);
        if (level > 0.0) {
            drawBody(dc, size, surface, full);
        }
        if (full) {
            return;
        }
        if (level > 0.0) {
            dc.drawBitmap(0, surface - SURFACE_ROWS, surfacePicture(_frame.toNumber()));
            if (_energy > 0.0) {
                drawBubbles(dc, size, surface);
                drawRipples(dc, surface);
            }
        }
        drawStream(dc, surface, streamTop, streamEnd);
        drawStream(dc, surface, _restTop, 1.0);
        if (level > 0.0 && streamTop < 1.0 && streamEnd >= 1.0) {
            drawFoam(dc, surface - LANDING);
        }
    }

    //! Unpacks one more picture. Called while the screen is calm, so a pour does not have to wait for it.
    //! Returns false when all are ready.
    function loadNext() as Boolean {
        if (_pictures.size() < FRAMES.size()) {
            _pictures.add(unpack(FRAMES[_pictures.size()]));
        }
        return _pictures.size() < FRAMES.size();
    }

    // Holding the picture itself, not the reference, keeps the system from unpacking it again.
    private function unpack(id as ResourceId) as Graphics.BitmapType {
        var picture = WatchUi.loadResource(id);
        return (picture instanceof Graphics.ResourceReference ? picture.get() : picture) as Graphics.BitmapType;
    }

    function unpackAgain() as Void {
        unpack(FRAMES[0]);
    }

    private function surfacePicture(index as Number) as Graphics.BitmapType {
        if (_pictures.size() == 0) {
            loadNext();
        }
        return _pictures[index % _pictures.size()];
    }

    private function drawBody(dc as Graphics.Dc, size as Number, surface as Float, full as Boolean) as Void {
        if (_body == null) {
            _body = unpack(Rez.Drawables.WaterBody);
        }
        dc.drawBitmap(0, surface < -16 ? -26 : surface - 10, _body as Graphics.BitmapType);
        if (full) {
            dc.setFill(Graphics.createColor(125, 0, 120, 60));
            dc.fillRectangle(0, 0, size, size);
        }
    }

    private function drawStream(dc as Graphics.Dc, surface as Float, from as Float, to as Float) as Void {
        if (from >= to) {
            return;
        }
        var length = surface - (level > 0.0 ? LANDING - 3 : 0);
        // The middle and the half width of the stream at a few heights, shared by its three layers.
        var rows = [] as Array<Array<Float>>;
        for (var i = 0; i <= STREAM_PARTS; i++) {
            var part = from + (to - from) * i / STREAM_PARTS;
            var y = part * length;
            rows.add([y, STREAM_X + 3 * Math.sin(y * 0.014 - _time * 5), 13 - 5 * part + 1.8 * Math.sin(y * 0.055 - _time * 21)] as Array<Float>);
        }
        dc.setFill(Graphics.createColor(170, 60, 150, 220));
        dc.fillPolygon(stream(rows, -1.0, 1.0));
        dc.setFill(Graphics.createColor(150, 130, 205, 250));
        dc.fillPolygon(stream(rows, -0.55, 0.5));
        dc.setFill(Graphics.createColor(220, 235, 250, 255));
        dc.fillPolygon(stream(rows, -0.45, -0.15));
    }

    //! Draws one part as it looks in the middle of a pour, for the speed test.
    function drawPart(dc as Graphics.Dc, part as Number) as Void {
        var wasLevel = level;
        var wasEnergy = _energy;
        level = 0.6;
        _energy = 0.8;
        if (part == 0) {
            drawBody(dc, 454, 180.0, false);
        } else if (part == 1) {
            dc.drawBitmap(0, 180 - SURFACE_ROWS, surfacePicture(0));
        } else if (part == 2) {
            drawStream(dc, 180.0, 0.0, 1.0);
        } else if (part == 3) {
            drawFoam(dc, 156.0);
        } else if (part == 4) {
            drawBubbles(dc, 454, 180.0);
        } else {
            drawRipples(dc, 180.0);
        }
        level = wasLevel;
        _energy = wasEnergy;
    }

    // Rings that spread over the surface; seen from the side they are flat ovals.
    private function drawRipples(dc as Graphics.Dc, surface as Float) as Void {
        dc.setPenWidth(2);
        for (var i = 0; i < 2; i++) {
            var age = _time * 1.3 + i / 2.0;
            age -= age.toNumber();
            dc.setStroke(Graphics.createColor((_energy * 150 * (1 - age)).toNumber(), 215, 240, 255));
            dc.drawEllipse(STREAM_X, surface - LANDING + 2, 14 + 62 * age, 4 + 15 * age);
        }
    }

    // Falling water gets faster, so the stream becomes thinner on its way down.
    private function stream(rows as Array<Array<Float>>, left as Float, right as Float) as Array<Graphics.Point2D> {
        var points = [] as Array<Graphics.Point2D>;
        for (var i = 0; i < rows.size(); i++) {
            points.add([rows[i][1] + left * rows[i][2], rows[i][0]] as Graphics.Point2D);
        }
        for (var i = rows.size() - 1; i >= 0; i--) {
            points.add([rows[i][1] + right * rows[i][2], rows[i][0]] as Graphics.Point2D);
        }
        return points;
    }

    private function drawFoam(dc as Graphics.Dc, surface as Float) as Void {
        dc.setFill(Graphics.createColor(120, 215, 240, 255));
        for (var i = 0; i < 5; i++) {
            var wobble = Math.sin(_time * 13 + i * 2.1);
            dc.fillEllipse(STREAM_X - 18 + i * 9, surface + 2 + wobble, 9 + 2 * wobble, 4 + wobble);
        }
        // Drops that jump out of the water where the stream lands.
        for (var i = 0; i < 6; i++) {
            var age = _time * (2.4 + i % 3 * 0.35) + i * 0.37;
            age -= age.toNumber();
            var side = (i % 2 == 0 ? 1 : -1) * (12 + i * 4);
            dc.setFill(Graphics.createColor(230 - (150 * age).toNumber(), 190, 230, 255));
            dc.fillCircle(STREAM_X + side * (0.4 + age), surface - (20 + i * 7 % 24) * 4 * age * (1 - age), i % 3 == 0 ? 4 : 2);
        }
    }

    // Air pulled down by the stream that rises and fades as the water calms.
    private function drawBubbles(dc as Graphics.Dc, size as Number, surface as Float) as Void {
        var depth = least(150.0, size - surface);
        dc.setPenWidth(1);
        for (var i = 0; i < 8; i++) {
            var age = _time * (0.5 + i % 4 * 0.14) + i * 0.29;
            age -= age.toNumber();
            var x = STREAM_X + (i * 37 % 110 - 62) * (0.5 + 0.5 * age) + 4 * Math.sin(_time * 5 + i);
            var y = surface + 14 + (depth - 14) * (0.3 + i % 5 * 0.15) * (1 - age);
            var alpha = (_energy * 150 * (1 - age * 0.6)).toNumber();
            dc.setStroke(Graphics.createColor(alpha, 225, 245, 255));
            dc.drawCircle(x, y, 2 + i % 3);
        }
    }
}

//! Lets the speed test use the pictures that are already unpacked.
var mainView as WaterView?;

class WaterView extends WatchUi.View {
    private const CENTERED = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    private const SOFT = 0xD5E6F5;
    private var _timer as Timer.Timer = new Timer.Timer();
    // The shortest time that watches allow for a timer. WatchUi.animate gives only 10 frames per second.
    private const FRAME_MS = 50;
    private var _pace as Number = 0;
    private var _ready as Boolean = false;
    private var _promptTimer as Timer.Timer = new Timer.Timer();
    private var _water as WaterLevel = new WaterLevel();
    private var _buttons as Graphics.BufferedBitmap?;
    private var _buttonsUndo as Boolean = false;
    // Status, goal and countdown lines, painted with their shadow.
    private const LABEL_Y = [48, 186, 409] as Array<Number>;
    private const LABEL_WIDTH = 240;
    private const LABEL_HEIGHT = 44;
    private var _labels as Array<Graphics.BufferedBitmap?> = [null, null, null] as Array<Graphics.BufferedBitmap?>;
    private var _labelKeys as Array<String> = ["", "", ""] as Array<String>;
    // What the screen shows, read from storage by readValues.
    private var _readAt as Number = 0;
    private var _total as Number = 0;
    private var _goal as Number = 1;
    private var _canUndo as Boolean = false;
    private var _status as String = "";
    private var _statusColor as Number = SOFT;
    private var _next as String = "";

    function initialize() {
        View.initialize();
    }

    function onShow() as Void {
        // Keeps the countdown right and clears the total at midnight while the app is open.
        _pace = 0;
        Screen.changed();
        _water.wake();
        setPace();
    }

    function onHide() as Void {
        _timer.stop();
        Screen.setReminder();
        Log.flush();
        _promptTimer.stop();
    }

    function openPrompt() as Void {
        if (getSyncer().promptDue) {
            LoginPrompt.open();
        }
    }

    // One timer for everything: fast while the water moves, then for the waiting work, then slow.
    private function setPace() as Void {
        var pace = Screen.moving ? FRAME_MS : Screen.reminderDue || !_ready ? 100 : 20000;
        if (pace != _pace) {
            _pace = pace;
            _timer.stop();
            _timer.start(method(:onTimer), pace, true);
        }
    }

    function onTimer() as Void {
        if (Screen.moving) {
            WatchUi.requestUpdate();
        } else if (Screen.reminderDue) {
            Screen.setReminder();
        } else if (!_ready) {
            // Unpacks one wave picture at a time.
            _ready = !_water.loadNext();
        } else {
            Log.flush();
            Screen.changed();
        }
        setPace();
    }

    //! Runs one part of the speed test. Returns null after the last one.
    function measure(dc as Graphics.Dc, part as Number) as String? {
        var names = ["body", "waves", "stream", "foam", "bubbles", "rings", "buttons", "number", "labels", "air", "read", "save", "unpack", "login"] as Array<String>;
        if (part >= names.size()) {
            return null;
        }
        dc.setAntiAlias(true);
        var times = part < 10 ? 5 : 1;
        var started = System.getTimer();
        for (var i = 0; i < times; i++) {
            if (part < 6) {
                _water.drawPart(dc, part);
            } else if (part == 6) {
                if (_buttons != null) {
                    dc.drawBitmap(Layout.BUTTONS_X, Layout.BUTTONS_Y, _buttons);
                }
            } else if (part == 7) {
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(Layout.CENTER, 118, Graphics.FONT_NUMBER_MEDIUM, "1750", CENTERED);
            } else if (part == 8) {
                drawLabel(dc, 0, "Synced", SOFT);
                drawLabel(dc, 1, "of 2800 ml", SOFT);
                drawLabel(dc, 2, "60 min", SOFT);
            } else if (part == 9) {
                dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
                dc.fillRectangle(0, 0, 454, 180);
            } else if (part == 10) {
                Screen.stale = true;
                readValues();
            } else if (part == 11) {
                Store.set("speedTest", started);
            } else if (part == 12) {
                _water.unpackAgain();
            } else {
                Tokens.load();
            }
        }
        var time = (System.getTimer() - started) / times;
        Store.remove("speedTest");
        return names[part] + " " + time;
    }

    private function readValues() as Void {
        var now = System.getTimer();
        if (!Screen.stale && (Screen.moving || now - _readAt < 1000)) {
            return;
        }
        Screen.stale = false;
        _readAt = now;
        _total = WaterStore.total();
        _goal = WaterStore.goal();
        _canUndo = WaterStore.canUndo();
        _next = NextReminder.text(NextReminder.registered(), Time.now().value(), Time.today().value(), WaterStore.startHour());
        readStatus();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        readValues();
        var total = _total;
        var goal = _goal;
        dc.setAntiAlias(true);
        _water.moveTo(total >= goal ? 1.0 : total.toFloat() / goal);
        _water.draw(dc);

        setPace();

        drawLabel(dc, 0, _status, _statusColor);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(Layout.CENTER, 118, Graphics.FONT_NUMBER_MEDIUM, total.toString(), CENTERED);
        drawLabel(dc, 1, total >= goal ? "Goal reached!" : "of " + goal + " ml", Graphics.COLOR_WHITE);

        if (_buttons == null || _buttonsUndo != _canUndo) {
            paintButtons();
        }
        dc.drawBitmap(Layout.BUTTONS_X, Layout.BUTTONS_Y, _buttons as Graphics.BufferedBitmap);
        drawLabel(dc, 2, _next, Graphics.COLOR_WHITE);
        if (getSyncer().promptDue && !Tokens.needsCode()) {
            // A new screen cannot be opened while this one is being drawn.
            _promptTimer.start(method(:openPrompt), 50, false);
        }
    }

    // The buttons only change with the undo arrow, so they are painted once on a see-through picture.
    private function paintButtons() as Void {
        if (_buttons == null) {
            _buttons = Graphics.createBufferedBitmap({ :width => 370, :height => 216, :alphaBlending => Graphics.ALPHA_BLENDING_FULL }).get() as Graphics.BufferedBitmap;
        }
        _buttonsUndo = _canUndo;
        var dc = (_buttons as Graphics.BufferedBitmap).getDc();
        dc.setAntiAlias(true);
        dc.setColor(Graphics.COLOR_TRANSPARENT, Graphics.COLOR_TRANSPARENT);
        dc.clear();
        for (var i = 0; i < Layout.AMOUNTS.size(); i++) {
            var x = Layout.BUTTON_X[i] - Layout.BUTTONS_X;
            var y = Layout.BUTTON_Y[i] - Layout.BUTTONS_Y;
            drawGlass(dc, x, y, Layout.GLASS_LEVEL[i]);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y + Layout.LABEL_OFFSET[i], Graphics.FONT_TINY, "+" + Layout.AMOUNTS[i], CENTERED);
        }
        drawTools(dc, _canUndo);
        drawBell(dc);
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

    private function readStatus() as Void {
        var text = "";
        var color = 0xFFC14D;
        if (Tokens.needsCode()) {
            text = "Tap to pair";
        } else if (Tokens.paired()) {
            var state = getSyncer().state;
            if (state == Syncer.SIGN_IN) {
                text = "Sign in again";
            } else if (state == Syncer.WAITING) {
                text = getSyncer().offline ? "No connection" : getSyncer().goalRefused ? "Goal not synced" : "Not synced";
            } else if (state == Syncer.IDLE && getSyncer().waterIgnored) {
                text = "Check water";
            } else if (state == Syncer.IDLE && getSyncer().goalIgnored) {
                text = "Check goal";
            } else {
                text = state == Syncer.BUSY ? "Syncing" : "Synced";
                color = SOFT;
            }
        }
        _status = text;
        _statusColor = color;
    }

    // Text is slow to draw, so each line is painted again only when it changes.
    private function drawLabel(dc as Graphics.Dc, slot as Number, text as String, color as Number) as Void {
        var key = text + color;
        if (!key.equals(_labelKeys[slot])) {
            if (_labels[slot] == null) {
                _labels[slot] = Graphics.createBufferedBitmap({ :width => LABEL_WIDTH, :height => LABEL_HEIGHT, :alphaBlending => Graphics.ALPHA_BLENDING_FULL }).get() as Graphics.BufferedBitmap;
            }
            paintLabel((_labels[slot] as Graphics.BufferedBitmap).getDc(), text, color);
            _labelKeys[slot] = key;
        }
        dc.drawBitmap(Layout.CENTER - LABEL_WIDTH / 2, LABEL_Y[slot] - LABEL_HEIGHT / 2, _labels[slot] as Graphics.BufferedBitmap);
    }

    // A dark shadow keeps small text readable on the moving water.
    private function paintLabel(dc as Graphics.Dc, text as String, color as Number) as Void {
        var x = LABEL_WIDTH / 2;
        var y = LABEL_HEIGHT / 2;
        dc.setAntiAlias(true);
        dc.setColor(Graphics.COLOR_TRANSPARENT, Graphics.COLOR_TRANSPARENT);
        dc.clear();
        dc.setColor(0x041C30, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + 2, y + 2, Graphics.FONT_XTINY, text, CENTERED);
        dc.drawText(x - 1, y - 1, Graphics.FONT_XTINY, text, CENTERED);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_XTINY, text, CENTERED);
    }

    private function drawBell(dc as Graphics.Dc) as Void {
        var x = Layout.CENTER - Layout.BUTTONS_X;
        var y = 380 - Layout.BUTTONS_Y;
        dc.setColor(SOFT, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y - 4, 7);
        dc.fillRectangle(x - 7, y - 4, 15, 8);
        dc.fillRoundedRectangle(x - 11, y + 3, 23, 3, 1);
        dc.fillCircle(x, y + 8, 3);
    }

    private function drawTools(dc as Graphics.Dc, canUndo as Boolean) as Void {
        var y = Layout.TOOL_Y - Layout.BUTTONS_Y;
        var x = Layout.UNDO_X - Layout.BUTTONS_X;
        var settings = Layout.SETTINGS_X - Layout.BUTTONS_X;
        dc.setColor(0x14283A, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, 32);
        dc.fillCircle(settings, y, 32);

        dc.setPenWidth(4);
        dc.setColor(canUndo ? Graphics.COLOR_WHITE : 0x5A6B7A, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(x, y + 1, 12, Graphics.ARC_CLOCKWISE, 150, 220);
        dc.fillPolygon([[x - 19, y - 13], [x - 17, y + 3], [x - 3, y - 5]] as Array<Graphics.Point2D>);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        x = settings;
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
