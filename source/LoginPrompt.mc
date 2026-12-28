import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! Tells the user that Garmin refused the login and how to renew it.
class LoginPromptView extends WatchUi.View {
    function initialize() {
        View.initialize();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var centered = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(0xFFC14D, Graphics.COLOR_BLACK);
        dc.clear();
        dc.drawText(227, 80, Graphics.FONT_TINY, "Sign in again", centered);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var lines = ["Garmin login ended.", "Your water is saved.", "On your PC, run", "update-login and", "copy the new app."] as Array<String>;
        for (var i = 0; i < lines.size(); i++) {
            dc.drawText(227, 138 + i * 38, Graphics.FONT_XTINY, lines[i], centered);
        }
        dc.setColor(0xE8F5FF, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(127, 334, 200, 64, 32);
        dc.setColor(0x06304F, Graphics.COLOR_TRANSPARENT);
        dc.drawText(227, 366, Graphics.FONT_XTINY, "Try again", centered);
    }
}

class LoginPromptDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onTap(event as WatchUi.ClickEvent) as Boolean {
        if (event.getCoordinates()[1] >= 324) {
            getSyncer().retry();
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
        }
        return true;
    }
}

module LoginPrompt {
    function open() as Void {
        getSyncer().promptDue = false;
        WatchUi.pushView(new LoginPromptView(), new LoginPromptDelegate(), WatchUi.SLIDE_LEFT);
    }
}
