"""Log in to Garmin once and create the encrypted login box for the watch app.

Unofficial: uses the open-source python-garminconnect library, not a Garmin API.
Your password is never saved. The token is saved only in encrypted form.
"""
import base64
import getpass
import json
import os
import sys
from pathlib import Path

import sync_box


def lifetime_hours(token):
    try:
        part = token.split(".")[1]
        claims = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))
        return round((claims["exp"] - claims["iat"]) / 3600, 1)
    except (IndexError, KeyError, ValueError, TypeError):
        return "unknown"


def pack(garmin, output):
    client = garmin.client
    if not (client.di_token and client.di_refresh_token and client.di_client_id):
        print("FAILED: Garmin did not give a renewable login, so the watch cannot use it.")
        return 1
    code, box = sync_box.seal(client.di_client_id, garmin.profile_id, client.di_refresh_token, client.di_token)
    sync_box.write(output, box)
    print(f"\nPASSED: encrypted login saved to {output}")
    print(f"Token sizes: {len(client.di_token)} and {len(client.di_refresh_token)} characters")
    print(f"Access token lifetime: {lifetime_hours(client.di_token)} hours")
    print(f"\nPairing code: {' '.join(code[i:i + 4] for i in range(0, 16, 4))}")
    print("Write it down for the watch. Do not share it: it unlocks the file.")
    return 0


def main():
    from garminconnect import Garmin

    # Without this, the library could load or save an unencrypted token file.
    os.environ.pop("GARMINTOKENS", None)
    folder = Path(__file__).resolve().parent.parent / "resources-sync"
    output = (folder if folder.is_dir() else Path.cwd()) / "sync_box.json"
    email = input("Garmin email: ").strip()
    password = getpass.getpass("Garmin password (hidden while you type): ")
    garmin = Garmin(email, password, prompt_mfa=lambda: input("Two-step code: ").strip())
    try:
        garmin.login()
    except Exception as error:
        print(f"Login failed: {type(error).__name__}: {error}")
        print("Do not keep retrying: Garmin may temporarily block repeated logins.")
        return 1
    return pack(garmin, output)


if __name__ == "__main__":
    sys.exit(main())
