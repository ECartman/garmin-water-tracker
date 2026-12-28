import Toybox.Application;
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.System;

//! Authenticated encryption (AES-256-CBC, then HMAC-SHA256) for the Garmin login token.
//! Layout of a sealed box: 16-byte IV, ciphertext, 32-byte MAC.
module Vault {
    const DEVICE_SALT = "vaultSalt";

    function bytes(text as String) as ByteArray {
        return StringUtil.convertEncodedString(text, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        }) as ByteArray;
    }

    function text(data as ByteArray) as String {
        return StringUtil.convertEncodedString(data, {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT
        }) as String;
    }

    function toBase64(data as ByteArray) as String {
        return StringUtil.convertEncodedString(data, {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_BASE64
        }) as String;
    }

    function fromBase64(encoded as String) as ByteArray {
        return StringUtil.convertEncodedString(encoded, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_BASE64,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        }) as ByteArray;
    }

    function hmac(key as ByteArray, message as ByteArray) as ByteArray {
        var code = new Cryptography.HashBasedMessageAuthenticationCode({
            :algorithm => Cryptography.HASH_SHA256, :key => key });
        code.update(message);
        return code.digest();
    }

    function cipher(master as ByteArray, iv as ByteArray) as Cryptography.Cipher {
        return new Cryptography.Cipher({
            :algorithm => Cryptography.CIPHER_AES256, :mode => Cryptography.MODE_CBC,
            :key => hmac(master, bytes("encrypt")), :iv => iv });
    }

    function seal(master as ByteArray, plain as String) as ByteArray {
        var data = bytes(plain);
        var padding = 16 - data.size() % 16;
        for (var i = 0; i < padding; i++) {
            data.add(padding);
        }
        var box = Cryptography.randomBytes(16);
        box.addAll(cipher(master, box.slice(0, 16)).encrypt(data));
        box.addAll(hmac(hmac(master, bytes("authenticate")), box));
        return box;
    }

    //! Returns null when the key is wrong or the box was changed.
    function open(master as ByteArray, box as ByteArray) as String? {
        var end = box.size() - 32;
        if (end < 32 || end % 16 != 0) {
            return null;
        }
        var expected = hmac(hmac(master, bytes("authenticate")), box.slice(0, end));
        var difference = 0;
        for (var i = 0; i < 32; i++) {
            difference |= expected[i] ^ box[end + i];
        }
        if (difference != 0) {
            return null;
        }
        var data = cipher(master, box.slice(0, 16)).decrypt(box.slice(16, end));
        return text(data.slice(0, data.size() - data[data.size() - 1]));
    }

    //! Ties stored data to this watch, so a copied storage file alone cannot be read.
    function deviceKey() as ByteArray {
        var salt = Application.Storage.getValue(DEVICE_SALT);
        if (!(salt instanceof String)) {
            salt = toBase64(Cryptography.randomBytes(32));
            Application.Storage.setValue(DEVICE_SALT, salt);
        }
        var identifier = System.getDeviceSettings().uniqueIdentifier;
        return hmac(fromBase64(salt as String), bytes(identifier == null ? "" : identifier));
    }
}
