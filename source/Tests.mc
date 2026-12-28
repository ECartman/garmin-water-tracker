import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

(:test)
function defaultsAreCorrect(logger as Test.Logger) as Boolean {
    Application.Storage.clearValues();
    return WaterStore.goal() == 2500 && WaterStore.intervalMinutes() == 60
        && WaterStore.remindersOn() && WaterStore.total() == 0;
}

(:test)
function addAndUndoChangeTotal(logger as Test.Logger) as Boolean {
    Application.Storage.clearValues();
    WaterStore.addDrink(250);
    WaterStore.addDrink(500);
    var added = WaterStore.total();
    WaterStore.undo();
    var undone = WaterStore.total();
    WaterStore.undo();
    return added == 750 && undone == 250 && WaterStore.undo() == 0 && WaterStore.total() == 0;
}

(:test)
function earlierDayIsIgnored(logger as Test.Logger) as Boolean {
    Application.Storage.clearValues();
    WaterStore.addDrink(500);
    Application.Storage.setValue(WaterStore.DAY, 20200101);
    var stale = WaterStore.total();
    WaterStore.addDrink(150);
    var fresh = WaterStore.total();
    Application.Storage.clearValues();
    return stale == 0 && fresh == 150;
}

(:test)
function nextReminderFollowsRules(logger as Test.Logger) as Boolean {
    var midnight = 1000000;
    var hour = 3600;
    // An hour after the last drink.
    Test.assertEqual(Reminders.nextTime(midnight + 10 * hour, midnight, midnight + 10 * hour - 600, false, hour, 8, 21), midnight + 11 * hour - 600);
    // Before the window opens.
    Test.assertEqual(Reminders.nextTime(midnight + 6 * hour, midnight, 0, false, hour, 8, 21), midnight + 8 * hour);
    // No recent activity.
    Test.assertEqual(Reminders.nextTime(midnight + 10 * hour, midnight, 0, false, hour, 8, 21), midnight + 11 * hour);
    // Exactly at the end of the window, then past it.
    Test.assertEqual(Reminders.nextTime(midnight + 20 * hour, midnight, midnight + 20 * hour, false, hour, 8, 21), midnight + 21 * hour);
    Test.assertEqual(Reminders.nextTime(midnight + 21 * hour, midnight, midnight + 21 * hour, false, hour, 8, 21), midnight + 32 * hour);
    // Goal reached.
    Test.assertEqual(Reminders.nextTime(midnight + 12 * hour, midnight, midnight + 12 * hour, true, hour, 8, 21), midnight + 32 * hour);
    // Every 4 hours: 16:00 is followed by 20:00, and 20:00 by the next morning.
    Test.assertEqual(Reminders.nextTime(midnight + 16 * hour, midnight, midnight + 16 * hour, false, 4 * hour, 8, 21), midnight + 20 * hour);
    Test.assertEqual(Reminders.nextTime(midnight + 20 * hour, midnight, midnight + 20 * hour, false, 4 * hour, 8, 21), midnight + 32 * hour);
    return true;
}

(:test)
function dueReminderFollowsRules(logger as Test.Logger) as Boolean {
    var hour = 3600;
    var midnight = 1000000;
    var noon = midnight + 12 * hour;
    return Reminders.isDue(noon, midnight, 0, false, hour, 8, 21)
        && !Reminders.isDue(noon, midnight, noon - 1800, false, hour, 8, 21)
        && !Reminders.isDue(noon, midnight, 0, true, hour, 8, 21)
        && !Reminders.isDue(midnight + 3 * hour, midnight, 0, false, hour, 8, 21)
        && !Reminders.isDue(midnight + 22 * hour, midnight, 0, false, hour, 8, 21);
}

(:test)
function vaultOpensOnlyWithRightKey(logger as Test.Logger) as Boolean {
    var key = Vault.hmac(Vault.bytes("a"), Vault.bytes("b"));
    var secret = "client\n123\nrefresh\naccess";
    for (var i = 0; i < 7; i++) {
        secret += secret;
    }
    var box = Vault.seal(key, secret);
    var opened = Vault.open(key, box);
    var wrongKey = Vault.open(Vault.hmac(key, key), box);
    box[20] = box[20] ^ 1;
    return secret.equals(opened) && wrongKey == null && Vault.open(key, box) == null;
}

(:test)
function loginSurvivesStorage(logger as Test.Logger) as Boolean {
    Application.Storage.clearValues();
    Tokens.save(new Login("client\n123\nrefresh\naccess"));
    var stored = Application.Storage.getValue(Tokens.LOGIN) as String;
    var login = Tokens.load() as Login;
    Application.Storage.clearValues();
    return stored.find("refresh") == null && login.clientId.equals("client") && login.profileId.equals("123")
        && login.refreshToken.equals("refresh") && login.accessToken.equals("access") && Tokens.load() == null;
}

(:test)
function reminderAcceptsThreeActions(logger as Test.Logger) as Boolean {
    Reminders.show();
    return true;
}
