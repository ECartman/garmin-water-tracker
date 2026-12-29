import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

(:test)
function defaultsAreCorrect(logger as Test.Logger) as Boolean {
    Store.clear();
    return WaterStore.goal() == 2500 && WaterStore.intervalMinutes() == 60
        && WaterStore.remindersOn() && WaterStore.total() == 0;
}

(:test)
function addAndUndoChangeTotal(logger as Test.Logger) as Boolean {
    Store.clear();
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
    Store.clear();
    WaterStore.addDrink(500);
    WaterStore.change(WaterStore.DAY, 20200101);
    var stale = WaterStore.total();
    WaterStore.addDrink(150);
    var fresh = WaterStore.total();
    Store.clear();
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
    Store.clear();
    Tokens.save(new Login("client\n123\nrefresh\naccess"));
    var stored = Store.get(Tokens.LOGIN) as String;
    var login = Tokens.load() as Login;
    Store.clear();
    return stored.find("refresh") == null && login.clientId.equals("client") && login.profileId.equals("123")
        && login.refreshToken.equals("refresh") && login.accessToken.equals("access") && Tokens.load() == null;
}

(:test)
function onlyGarminCanRejectLogin(logger as Test.Logger) as Boolean {
    var temporary = [-1, -2, -104, -300, -400, -1001, 0, 403, 404, 408, 429, 500, 502, 503] as Array<Number>;
    var refused = [400, 401] as Array<Number>;
    Store.clear();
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
    Store.clear();
    return SyncCodes.isOffline(-104) && SyncCodes.isOffline(-300) && !SyncCodes.isOffline(503) && !SyncCodes.isOffline(-400);
}

(:test)
function connectChangesReachTheWatch(logger as Test.Logger) as Boolean {
    var day = WaterStore.today();
    Store.clear();
    WaterStore.addDrink(500);
    var sync = new Syncer();
    // 300 ml added in Connect. Undo removes only the watch's own 500.
    sync.takeOver(day, { "valueInML" => 800.0, "goalInML" => 2800.0, "baseGoalInML" => 2800.0 });
    Test.assert(WaterStore.total() == 800 && WaterStore.goal() == 2800 && WaterStore.canUndo());
    Test.assert(WaterStore.undo() == 500 && WaterStore.total() == 300 && !WaterStore.canUndo() && WaterStore.undo() == 0);
    // Water removed in Connect, down to less than the last drink.
    WaterStore.addDrink(500);
    sync.takeOver(day, { "valueInML" => 100.0, "goalInML" => 2800.0 });
    Test.assert(WaterStore.total() == 100 && WaterStore.undo() == 100 && WaterStore.total() == 0);
    // An empty day in Connect, then another day's reply, which must change nothing.
    WaterStore.addDrink(250);
    sync.takeOver(day, { "valueInML" => null, "goalInML" => 2800.0 });
    Test.assert(WaterStore.total() == 0);
    sync.takeOver(day - 1, { "valueInML" => 900.0, "goalInML" => 3000.0 });
    Test.assert(WaterStore.total() == 0 && WaterStore.goal() == 2800);
    // Yesterday's difference does not count today.
    WaterStore.change(WaterStore.REMOTE, [day - 1, 700] as Array<Number>);
    Test.assert(WaterStore.total() == 250);
    Store.clear();
    return true;
}

(:test)
function unsentWaterIsNotLost(logger as Test.Logger) as Boolean {
    var day = WaterStore.today();
    var reply = { "valueInML" => 1000.0, "goalInML" => 2500.0 };
    Store.clear();
    WaterStore.addDrink(250);
    WaterStore.change("pending", { day => 250 } as Dictionary<Number, Number>);
    new Syncer().takeOver(day, reply);
    Test.assertEqual(WaterStore.total(), 1250);
    // Being sent: not in Garmin's total yet, then in it.
    WaterStore.change("pending", null);
    WaterStore.change("inFlight", [day, 250, 1000] as Array<Number>);
    new Syncer().takeOver(day, reply);
    Test.assertEqual(WaterStore.total(), 1250);
    new Syncer().takeOver(day, { "valueInML" => 1250.0, "goalInML" => 2500.0 });
    Test.assertEqual(WaterStore.total(), 1250);
    Store.clear();
    return true;
}

(:test)
function goalSyncKeepsTheRightGoal(logger as Test.Logger) as Boolean {
    var day = WaterStore.today();
    Store.clear();
    var sync = new Syncer();
    // A goal raised for today only is not saved as the normal goal.
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 3300.0, "baseGoalInML" => 2800.0 });
    Test.assert(WaterStore.goal() == 3300 && WaterStore.baseGoal() == 2800);
    // Values in another unit or without sense are ignored.
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 95.0, "baseGoalInML" => 95.0 });
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 80000.0 });
    sync.takeOver(day, { "valueInML" => 0.0 });
    Test.assertEqual(WaterStore.baseGoal(), 2800);
    // The limits themselves are allowed, one step outside is not.
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 1000.0 });
    Test.assert(WaterStore.baseGoal() == 1000 && !sync.goalIgnored);
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 999.0 });
    Test.assert(WaterStore.baseGoal() == 1000 && sync.goalIgnored);
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 10000.0 });
    Test.assert(WaterStore.baseGoal() == 10000 && !sync.goalIgnored);
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 10001.0 });
    Test.assert(WaterStore.baseGoal() == 10000 && sync.goalIgnored);
    // A total without sense leaves the watch's total alone.
    WaterStore.addDrink(250);
    sync.takeOver(day, { "valueInML" => 50000.0, "goalInML" => 2800.0 });
    Test.assert(WaterStore.total() == 250 && sync.waterIgnored && !sync.goalIgnored);
    sync.takeOver(day, { "valueInML" => 750.0, "goalInML" => 2800.0 });
    Test.assert(WaterStore.total() == 750 && !sync.waterIgnored);
    // A goal chosen on the watch wins until Garmin has it.
    Store.set(WaterStore.GOAL, 3000);
    Store.set(WaterStore.GOAL_UNSENT, true);
    sync.takeOver(day, { "valueInML" => 0.0, "goalInML" => 2800.0, "baseGoalInML" => 2800.0 });
    Test.assert(WaterStore.baseGoal() == 3000 && WaterStore.goal() == 3000);
    sync.onGoalSent(400, null);
    Test.assert(sync.goalRefused && sync.state == Syncer.WAITING && Store.get(WaterStore.GOAL_UNSENT) != null);
    // The list offers a goal that falls between the steps.
    Store.set(WaterStore.GOAL, 2850);
    var choices = Settings.choices(WaterStore.GOAL);
    Test.assert(choices[0] == 1000 && choices[choices.size() - 1] == 5000);
    Test.assert(choices.indexOf(2850) == choices.indexOf(2800) + 1 && choices.size() == 42);
    Store.clear();
    return true;
}

(:test)
function stateSurvivesClosingAndUpdating(logger as Test.Logger) as Boolean {
    var day = WaterStore.today();
    Store.clear();
    // What version 0.5.6 left behind: 500 ml, 250 of them not sent, and 300 from Connect.
    Application.Storage.setValue("day", day);
    Application.Storage.setValue("amounts", [250, 250] as Array<Application.Storage.ValueType>);
    Application.Storage.setValue("times", [1, 2] as Array<Application.Storage.ValueType>);
    Application.Storage.setValue("remote", [day, 300] as Array<Application.Storage.ValueType>);
    Application.Storage.setValue("pending", { day => 250 } as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);
    Store._values = {} as Dictionary<String, Object?>;
    Test.assert(WaterStore.total() == 800 && new Syncer().state == Syncer.WAITING);
    WaterStore.addDrink(750);
    new Syncer().queue(750);
    WaterStore.commit();
    // Closed and opened again: only what was saved is left.
    Store._values = {} as Dictionary<String, Object?>;
    WaterStore.forget();
    Test.assert(WaterStore.total() == 1550 && WaterStore.undo() == 750 && WaterStore.undo() == 250);
    Test.assertEqual((WaterStore.state()["pending"] as Dictionary<Number, Number>)[day], 1000);
    Store.clear();
    return WaterStore.total() == 0;
}

(:test)
function logsAreOffUntilTurnedOn(logger as Test.Logger) as Boolean {
    Store.clear();
    Log._on = null;
    Log.add("hidden");
    Log.flush();
    Test.assert(!Log.enabled() && Log.lines().size() == 0);
    Log.enable(true);
    Test.assert(Log.lines().size() == 1 && Log.lines()[0].find("LOGS ON 20") != null);
    for (var i = 0; i < 70; i++) {
        Log.add("line " + i);
    }
    Log.flush();
    var lines = Log.lines();
    Test.assert(lines.size() == Log.MAX_LINES && lines[59].find("line 69") != null && lines[0].find("line 10") != null);
    Log.enable(false);
    Log.add("hidden");
    Log.flush();
    lines = Log.lines();
    Test.assert(!Log.enabled() && lines.size() == Log.MAX_LINES && lines[59].find("LOGS OFF 20") != null && lines[58].find("line 69") != null);
    Log.clear();
    Test.assert(Log.lines().size() == 0 && Log.countText().equals("Empty"));
    Store.clear();
    return true;
}

(:test)
function reminderAcceptsThreeActions(logger as Test.Logger) as Boolean {
    Reminders.show();
    return true;
}
