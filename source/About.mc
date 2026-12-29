import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

module About {
    const VERSION = "0.5.2";
    // Both numbers are raised by tools/new_version.py.
    const BUILD = 15;

    function text() as String {
        return "Version " + VERSION + " (build " + BUILD + ")";
    }

    function open() as Void {
        WatchUi.pushView(new AboutView(), new WatchUi.BehaviorDelegate(), WatchUi.SLIDE_LEFT);
    }
}

class AboutView extends WatchUi.View {
    private var _icon as WatchUi.BitmapResource;

    function initialize() {
        View.initialize();
        _icon = WatchUi.loadResource(Rez.Drawables.LauncherIcon) as WatchUi.BitmapResource;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var centered = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var middle = dc.getWidth() / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.drawBitmap(middle - _icon.getWidth() / 2, 100 - _icon.getHeight() / 2, _icon);
        dc.drawText(middle, 182, Graphics.FONT_SMALL, WatchUi.loadResource(Rez.Strings.AppName) as String, centered);
        dc.setColor(0x7CCBFF, Graphics.COLOR_TRANSPARENT);
        dc.drawText(middle, 232, Graphics.FONT_XTINY, About.text(), centered);
        dc.setColor(0x8899A8, Graphics.COLOR_TRANSPARENT);
        dc.drawText(middle, 392, Graphics.FONT_XTINY, Speed.text(), centered);
        dc.setColor(0xD5E6F5, Graphics.COLOR_TRANSPARENT);
        dc.drawText(middle, 296, Graphics.FONT_XTINY, "by", centered);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(middle, 336, Graphics.FONT_TINY, "Eduardo Vindas", centered);
    }
}
