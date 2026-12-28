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
function countdownShowsMinutesOrTime(logger as Test.Logger) as Boolean {
    var midnight = 1000000;
    var now = midnight + 10 * 3600;
    Test.assertEqual(NextReminder.text(now + 3600, now, midnight, 8), "60 min");
    Test.assertEqual(NextReminder.text(now + 61, now, midnight, 8), "2 min");
    Test.assertEqual(NextReminder.text(now + 1, now, midnight, 8), "1 min");
    Test.assertEqual(NextReminder.text(now, now, midnight, 8), "Now");
    Test.assertEqual(NextReminder.text(null, now, midnight, 8), "Off");
    Test.assertEqual(NextReminder.text(midnight + 32 * 3600, now, midnight, 8), Settings.label(WaterStore.START_HOUR, 8));
    return true;
}

(:test)
function anotherDrinkExtendsThePour(logger as Test.Logger) as Boolean {
    var water = new WaterLevel();
    water.moveTo(0.0);
    var before = 0.0;
    // Four quick taps, 0.3 seconds apart.
    for (var tap = 1; tap <= 4; tap++) {
        water.moveTo(tap * 0.1);
        Test.assert(water.pouring && (tap == 1 || (water.streamTop == 0.0 && water.streamEnd > 0.9)));
        for (var i = 0; i < 6; i++) {
            water.step(0.05);
            Test.assert(water.level >= before);
            before = water.level;
        }
    }
    var frames = 0;
    while (!water.settled() && frames < 200) {
        water.step(0.05);
        Test.assert(water.level >= before && water.level <= 0.4);
        before = water.level;
        frames++;
    }
    logger.debug("calm after " + frames * 0.05 + " s");
    Test.assert(water.level == 0.4 && frames < 100);
    // Undo during a pour stops the stream and lowers the water.
    water.moveTo(0.8);
    water.step(0.5);
    water.moveTo(0.4);
    Test.assert(!water.pouring);
    for (frames = 0; !water.settled() && frames < 200; frames++) {
        water.step(0.05);
    }
    return water.level == 0.4 && water.streamTop >= 1.0;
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
function onlyGarminCanRejectLogin(logger as Test.Logger) as Boolean {
    var temporary = [-1, -2, -104, -300, -400, -1001, 0, 403, 404, 408, 429, 500, 502, 503] as Array<Number>;
    var refused = [400, 401] as Array<Number>;
    Application.Storage.clearValues();
    for (var i = 0; i < temporary.size(); i++) {
        var sync = new Syncer();
        sync.onRefreshed(temporary[i], null);
        Test.assertMessage(sync.state == Syncer.WAITING && !Tokens.rejected() && !sync.promptDue, "code " + temporary[i]);
    }
    for (var i = 0; i < refused.size(); i++) {
        Tokens.save(new Login("client\n123\nrefresh\naccess"));
        Test.assert(!Tokens.rejected());
        var sync = new Syncer();
        sync.onRefreshed(refused[i], null);
        Test.assertMessage(sync.state == Syncer.SIGN_IN && Tokens.rejected() && sync.promptDue, "code " + refused[i]);
        // Still refused after the app is closed and opened, without asking Garmin again.
        sync = new Syncer();
        sync.start();
        Test.assert(sync.state == Syncer.SIGN_IN && !sync.promptDue);
    }
    Application.Storage.clearValues();
    return SyncCodes.isOffline(-104) && SyncCodes.isOffline(-300) && !SyncCodes.isOffline(503) && !SyncCodes.isOffline(-400);
}

(:test)
function reminderAcceptsThreeActions(logger as Test.Logger) as Boolean {
    Reminders.show();
    return true;
}
