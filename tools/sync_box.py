"""Pack a Garmin login into an encrypted box that only a one-time code can open."""
import base64
import hashlib
import hmac
import json
import os
import secrets

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROUNDS = 2000


def _hmac(key, message):
    return hmac.new(key, message, hashlib.sha256).digest()


def seal(client_id, profile_id, refresh_token, access_token, code=None):
    """Return (code, box). The code is never stored in the box."""
    code = code or "".join(secrets.choice("0123456789") for _ in range(16))
    salt, iv = os.urandom(32), os.urandom(16)
    key = _hmac(code.encode(), salt)
    for _ in range(ROUNDS):
        key = _hmac(code.encode(), key)
    plain = "\n".join([client_id, str(profile_id or ""), refresh_token, access_token]).encode()
    padding = 16 - len(plain) % 16
    encryptor = Cipher(algorithms.AES(_hmac(key, b"encrypt")), modes.CBC(iv)).encryptor()
    sealed = iv + encryptor.update(plain + bytes([padding]) * padding) + encryptor.finalize()
    sealed += _hmac(_hmac(key, b"authenticate"), sealed)
    encode = lambda data: base64.b64encode(data).decode()
    return code, {"id": secrets.token_hex(8), "salt": encode(salt), "rounds": ROUNDS, "data": encode(sealed)}


def write(path, box):
    with open(path, "w", encoding="utf-8") as output:
        json.dump(box, output)
