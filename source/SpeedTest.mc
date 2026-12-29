import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

//! Measures each part of the main screen on the watch itself. Opened by a tap on the About screen.
class SpeedView extends WatchUi.View {
    private const EMPTY_FRAMES = 12;
    private var _lines as Array<String> = [] as Array<String>;
    private var _frames as Number = 0;
    private var _part as Number = 0;
    private var _started as Number = 0;
    private var _done as Boolean = false;
    private var _timer as Timer.Timer = new Timer.Timer();

    function initialize() {
        View.initialize();
    }

    function onShow() as Void {
        Log.add("test started");
        _timer.start(method(:nextFrame), 50, true);
    }

    function onHide() as Void {
        _timer.stop();
    }

    function nextFrame() as Void {
        if (_done) {
            _timer.stop();
        }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var main = mainView;
        if (!_done && main != null) {
            if (_frames <= EMPTY_FRAMES) {
                // How fast the watch can show frames with nothing on them.
                if (_frames == 0) {
                    _started = System.getTimer();
                } else if (_frames == EMPTY_FRAMES) {
                    _lines.add("empty " + (System.getTimer() - _started) / EMPTY_FRAMES);
                }
                _frames++;
            } else {
                // One part for each frame, because the system stops code that runs too long.
                var line = main.measure(dc, _part);
                _part++;
                if (line == null) {
                    _done = true;
                    for (var i = 0; i < _lines.size(); i++) {
                        Log.add("test " + _lines[i]);
                    }
                    Log.flush();
                } else {
                    _lines.add(line);
                }
            }
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var centered = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.drawText(227, 52, Graphics.FONT_XTINY, _done ? "Milliseconds" : "Testing...", centered);
        if (_done) {
            for (var i = 0; i < _lines.size(); i++) {
                dc.drawText(i % 2 == 0 ? 135 : 319, 98 + i / 2 * 38, Graphics.FONT_XTINY, _lines[i], centered);
            }
        }
    }
}

class AboutDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onTap(event as WatchUi.ClickEvent) as Boolean {
        WatchUi.pushView(new SpeedView(), new WatchUi.BehaviorDelegate(), WatchUi.SLIDE_LEFT);
        return true;
    }
}
