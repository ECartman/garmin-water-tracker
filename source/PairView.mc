import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

//! Asks for the one-time code that unlocks the login packed into this build.
class PairView extends WatchUi.View {
    const LENGTH = 16;
    private const KEYS = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "Del", "0", ""] as Array<String>;
    private const PER_TICK = 40;
    private var _code as String = "";
    private var _message as String = "";
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _key as ByteArray = []b;
    private var _codeBytes as ByteArray = []b;
    private var _left as Number = 0;

    function initialize() {
        View.initialize();
    }

    function onHide() as Void {
        _timer.stop();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var centered = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var shown = _message;
        if (shown.equals("")) {
            shown = _code.equals("") ? "Enter code" : _code.length() + " of " + LENGTH;
        }
        dc.drawText(227, 45, Graphics.FONT_XTINY, shown, centered);
        dc.setColor(0x6CC8FA, Graphics.COLOR_TRANSPARENT);
        var tail = _code.length() > 4 ? _code.substring(_code.length() - 4, _code.length()) as String : _code;
        dc.drawText(227, 85, Graphics.FONT_XTINY, tail, centered);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < KEYS.size(); i++) {
            dc.drawText(127 + i % 3 * 100, 145 + i / 3 * 78, KEYS[i].length() > 1 ? Graphics.FONT_XTINY : Graphics.FONT_MEDIUM, KEYS[i], centered);
        }
    }

    function tap(x as Number, y as Number) as Void {
        if (_left > 0 || y < 106 || y >= 418 || x < 77 || x >= 377) {
            return;
        }
        var key = KEYS[(y - 106) / 78 * 3 + (x - 77) / 100];
        _message = "";
        if (key.equals("Del")) {
            _code = _code.length() > 0 ? _code.substring(0, _code.length() - 1) as String : "";
        } else {
            _code += key;
        }
        if (_code.length() == LENGTH) {
            _message = "Unlocking...";
            _codeBytes = Vault.bytes(_code);
            var box = Tokens.box();
            _key = Vault.hmac(_codeBytes, Vault.fromBase64(box["salt"] as String));
            _left = box["rounds"] as Number;
            _timer.start(method(:work), 50, true);
        }
        WatchUi.requestUpdate();
    }

    // The watch stops code that runs too long, so the slow key steps are split up.
    function work() as Void {
        for (var i = 0; i < PER_TICK && _left > 0; i++) {
            _key = Vault.hmac(_codeBytes, _key);
            _left--;
        }
        if (_left > 0) {
            return;
        }
        _timer.stop();
        var box = Tokens.box();
        var plain = Vault.open(_key, Vault.fromBase64(box["data"] as String));
        _code = "";
        _key = []b;
        _codeBytes = []b;
        if (plain == null) {
            _message = "Wrong code";
            WatchUi.requestUpdate();
            return;
        }
        Tokens.save(new Login(plain));
        Application.Storage.setValue(Tokens.BOX_ID, box["id"] as String);
        // Amounts saved while the old login was refused are sent now.
        getSyncer().forgetLogin();
        getSyncer().start();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}

class PairDelegate extends WatchUi.BehaviorDelegate {
    private var _view as PairView;

    function initialize(view as PairView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onTap(event as WatchUi.ClickEvent) as Boolean {
        var point = event.getCoordinates();
        _view.tap(point[0], point[1]);
        return true;
    }
}

module Pairing {
    function open() as Void {
        var view = new PairView();
        WatchUi.pushView(view, new PairDelegate(view), WatchUi.SLIDE_LEFT);
    }
}
