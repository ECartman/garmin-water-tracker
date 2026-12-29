import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! The Garmin login, held encrypted in storage.
class Login {
    var clientId as String;
    var profileId as String;
    var refreshToken as String;
    var accessToken as String;

    function initialize(plain as String) {
        var fields = [] as Array<String>;
        var rest = plain;
        for (var i = 0; i < 3; i++) {
            var split = rest.find("\n") as Number;
            fields.add(rest.substring(0, split) as String);
            rest = rest.substring(split + 1, rest.length()) as String;
        }
        clientId = fields[0];
        profileId = fields[1];
        refreshToken = fields[2];
        accessToken = rest;
    }

    function serialize() as String {
        return clientId + "\n" + profileId + "\n" + refreshToken + "\n" + accessToken;
    }
}

module Tokens {
    const LOGIN = "login";
    const BOX_ID = "boxId";
    const REJECTED = "loginRejected";

    function save(login as Login) as Void {
        Application.Storage.setValue(LOGIN, Vault.toBase64(Vault.seal(Vault.deviceKey(), login.serialize())));
        Application.Storage.deleteValue(REJECTED);
    }

    function load() as Login? {
        var stored = Application.Storage.getValue(LOGIN);
        if (!(stored instanceof String)) {
            return null;
        }
        var plain = Vault.open(Vault.deviceKey(), Vault.fromBase64(stored));
        return plain == null ? null : new Login(plain);
    }

    function paired() as Boolean {
        return Application.Storage.getValue(LOGIN) instanceof String;
    }

    //! True after Garmin refused the login. Only a new login or the user's retry clears it.
    function rejected() as Boolean {
        return Application.Storage.getValue(REJECTED) != null;
    }

    function setRejected() as Void {
        Application.Storage.setValue(REJECTED, true);
    }

    function clearRejected() as Void {
        Application.Storage.deleteValue(REJECTED);
    }

    function forget() as Void {
        Application.Storage.deleteValue(LOGIN);
        Application.Storage.deleteValue(REJECTED);
    }

    var _boxId as Object?;
    var _boxRead as Boolean = false;

    function box() as Dictionary {
        return WatchUi.loadResource(Rez.JsonData.SyncBox) as Dictionary;
    }

    //! True when this build carries a login that has not been unlocked yet.
    function needsCode() as Boolean {
        if (!_boxRead) {
            _boxId = box()["id"];
            _boxRead = true;
        }
        var id = _boxId;
        var opened = Application.Storage.getValue(BOX_ID);
        return id instanceof String && !(opened instanceof String && id.equals(opened));
    }
}
