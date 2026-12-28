import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

(:glance)
class WaterGlance extends WatchUi.GlanceView {
    function initialize() {
        GlanceView.initialize();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var total = WaterStore.total();
        var goal = WaterStore.goal();
        var width = dc.getWidth();
        var middle = dc.getHeight() / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, middle - 30, Graphics.FONT_GLANCE, "Water", Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(0, middle + 30, Graphics.FONT_GLANCE, total + " / " + goal + " ml", Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(0x333333, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, middle - 4, width, 8);
        dc.setColor(0x2AA8FF, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, middle - 4, total >= goal ? width : width * total / goal, 8);
    }
}
