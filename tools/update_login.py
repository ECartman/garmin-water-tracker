"""Put a new Garmin login into the watch app: log in, build, then clean up.

Start it with update-login.cmd in the project folder.
"""
import importlib.util
import os
import shutil
import subprocess
import sys
import winreg
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent
BOX = PROJECT / "resources-sync" / "sync_box.json"
KEY = PROJECT.parent / "developer_key.der"
# Kept apart from bin/WaterTracker.prg, which never contains a login.
OUTPUT = PROJECT / "bin" / "with-login"
APP = OUTPUT / "WaterTracker.prg"


def find_java_home():
    # A terminal opened before Java was installed does not have the variable yet.
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment") as key:
            return winreg.QueryValueEx(key, "JAVA_HOME")[0]
    except OSError:
        return os.environ.get("JAVA_HOME")


def find_tools():
    java_home = find_java_home()
    java = Path(java_home) / "bin" / "java.exe" if java_home else None
    if java is None or not java.is_file():
        found = shutil.which("java")
        java = Path(found) if found else None
    config = Path(os.environ["APPDATA"]) / "Garmin" / "ConnectIQ" / "current-sdk.cfg"
    compiler = Path(config.read_text(encoding="utf-8").strip()) / "bin" / "monkeybrains.jar" if config.is_file() else None
    for name, path in (("Java", java), ("Garmin SDK", compiler), ("Signing key", KEY)):
        if path is None or not path.is_file():
            print(f"FAILED: {name} was not found.")
            return None
    return java, compiler


def packages_ready():
    missing = [name for name in ("garminconnect", "cryptography") if importlib.util.find_spec(name) is None]
    if not missing:
        return True
    print(f"Missing Python packages: {', '.join(missing)}")
    if input("Install them now? (y/n): ").strip().lower() != "y":
        return False
    result = subprocess.run([sys.executable, "-m", "pip", "install", *missing])
    importlib.invalidate_caches()
    return result.returncode == 0


def clear_login():
    BOX.write_text("{}\n", encoding="utf-8")


def delete_built_app():
    if OUTPUT.is_dir():
        shutil.rmtree(OUTPUT)


def show_folder():
    subprocess.Popen(["explorer", "/select,", str(APP)])


def build(java, compiler):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    result = subprocess.run(
        [java, "-jar", compiler, "-f", PROJECT / "monkey.jungle", "-y", KEY, "-d", "venu3", "-w", "-l", "2", "-r", "-o", APP],
        cwd=PROJECT, capture_output=True, text=True)
    if result.returncode != 0 or not APP.is_file():
        print("FAILED: the app could not be built.")
        print(result.stdout + result.stderr)
        return False
    return True


def main():
    print("Step 1 of 4: checking the tools")
    tools = find_tools()
    if tools is None or not packages_ready():
        return 1
    clear_login()
    delete_built_app()
    # A build problem must show up before the login: Garmin blocks repeated logins.
    if not build(*tools):
        delete_built_app()
        return 1
    delete_built_app()

    import setup_sync
    built = False
    try:
        print("\nStep 2 of 4: Garmin login")
        if setup_sync.main() != 0:
            return 1
        print("\nStep 3 of 4: building the app")
        built = build(*tools)
    finally:
        clear_login()
        if not built:
            delete_built_app()
    if not built:
        return 1

    print("PASSED: the app with your login is ready.")
    print("\nStep 4 of 4: the watch. Write down the code above first.")
    print("  1. Connect the watch by USB.")
    print("  2. A folder opens now. Copy WaterTracker.prg from it to GARMIN/Apps on the watch.")
    print("     Replace the old file.")
    print("  3. Unplug the watch and open the app. Tap 'Tap to pair' and type the code.")
    print("  4. Add a drink and wait until the watch shows 'Synced'.")
    print(f"\nThe file: {APP}")
    print("It contains your encrypted login. Do not share it.")
    show_folder()
    print("\nDO NOT DELETE IT YET. The watch needs it first.")
    while True:
        answer = input("Only when the watch shows 'Synced', type DELETE to remove it from this PC: ").strip()
        if answer.upper() == "DELETE":
            break
        print("Nothing was deleted. The file is still there.")
    delete_built_app()
    print("Deleted. The login is now only on the watch.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (KeyboardInterrupt, EOFError):
        print("\nStopped.")
        if APP.is_file():
            print(f"The app with your login is still here: {APP}")
        sys.exit(1)
