"""Make a new version of the watch app: version +0.0.1, build +1, compile, save in git.

Start it with new-version.cmd in the project folder, or: new_version.py "what changed" ["more text"]
For a bigger step, set VERSION in source/About.mc yourself first: 0.6.0 there gives 0.6.1.
"""
import json
import re
import subprocess
import sys

from update_login import BOX, KEY, PROJECT, find_tools

ABOUT = PROJECT / "source" / "About.mc"
APP = PROJECT / "bin" / "WaterTracker.prg"
APP_PARTS = ("source", "source-live", "resources", "manifest.xml", "monkey.jungle")
VERSION = re.compile(r'(const VERSION = ")(\d+)\.(\d+)\.(\d+)(")')
BUILD = re.compile(r"(const BUILD = )(\d+)")


def git(*arguments):
    return subprocess.run(["git", "-C", PROJECT, *arguments], capture_output=True, text=True, encoding="utf-8")


def next_numbers(text):
    """Return the text with both numbers raised, and the new version and build."""
    major, minor, patch = VERSION.search(text).groups()[1:4]
    version, build = f"{major}.{minor}.{int(patch) + 1}", int(BUILD.search(text)[2]) + 1
    text = VERSION.sub(lambda match: match[1] + version + match[5], text)
    return BUILD.sub(lambda match: match[1] + str(build), text), version, build


def compile_app(java, compiler):
    new = APP.with_name("new-version.prg")
    APP.parent.mkdir(exist_ok=True)
    result = subprocess.run(
        [java, "-jar", compiler, "-f", PROJECT / "monkey.jungle", "-y", KEY, "-d", "venu3", "-w", "-l", "2", "-r", "-o", new],
        cwd=PROJECT, capture_output=True, text=True)
    if result.returncode != 0 or not new.is_file():
        print(result.stdout + result.stderr)
        return False
    new.replace(APP)
    return True


def main(messages):
    tools = find_tools()
    if tools is None:
        return 1
    if BOX.is_file() and json.loads(BOX.read_text(encoding="utf-8")):
        print("STOPPED: a login is still in sync_box.json. Run update-login first, it cleans up.")
        return 1
    changes = git("status", "--porcelain", "--", *APP_PARTS)
    if changes.returncode != 0:
        print(f"FAILED: {changes.stderr}")
        return 1
    if not changes.stdout.strip():
        print("Nothing changed in the app since the last version.")
        return 1
    print(f"Changed files:\n{changes.stdout}")
    messages = messages or [input("What changed? ").strip()]
    if not messages[0]:
        print("Stopped. Nothing was changed.")
        return 1

    before = ABOUT.read_bytes()
    text, version, build = next_numbers(before.decode("utf-8"))
    ABOUT.write_bytes(text.encode("utf-8"))
    saved = False
    try:
        if not compile_app(*tools):
            print("FAILED: the app could not be built.")
            return 1
        messages = [f"{messages[0]} ({version}, build {build})", *messages[1:]]
        for step in (("add", "-A"), ("commit", "-q", *(part for message in messages for part in ("-m", message)))):
            result = git(*step)
            if result.returncode != 0:
                print(f"FAILED: git could not save the version.\n{result.stdout}{result.stderr}")
                return 1
        saved = True
    finally:
        if not saved:
            ABOUT.write_bytes(before)
            print("The old version number is back.")
    print(f"DONE: version {version} (build {build})\n{APP}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
