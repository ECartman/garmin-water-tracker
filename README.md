# Water Tracker for Garmin Venu 3

A watch app that counts the water you drink, reminds you to drink more, and can
send the amount to Garmin Connect.

![Main screen](docs/two-way-sync.png)

- [What it does](#what-it-does)
- [Important: Garmin can break the sync](#important-garmin-can-break-the-sync)
- [How to use it](#how-to-use-it)
- [What you need](#what-you-need)
- [Install without Garmin sync](#install-without-garmin-sync)
- [Install with Garmin sync](#install-with-garmin-sync)
- [Keep your login safe](#keep-your-login-safe)
- [Problems and solutions](#problems-and-solutions)
- [For developers](#for-developers)

## What it does

- Adds 250, 500 or 750 ml with one tap. The watch fills with water as you drink.
- Daily goal: 2500 ml by default.
- Reminders: every hour from 8:00 to 21:00 by default. They stop when you reach the goal.
- Undo for a wrong tap.
- Optional sync with Garmin Connect, in both directions (water and goal).
- Works without sync too. Then nothing leaves the watch.

> **Garmin sync is not official and could stop working at any time.**
> Read [Important: Garmin can break the sync](#important-garmin-can-break-the-sync).

## Important: Garmin can break the sync

The Connect IQ SDK has no function to write water or the water goal to Garmin Connect.
So this app uses **Garmin web services that are not part of the SDK**. Garmin does not
document them for apps like this one, and does not promise that they will stay the same.

**Garmin can change, limit or close these services at any time, without notice.** If that
happens, the sync can behave differently or stop working completely, and an update of this
app may not be able to fix it.

| Part of the app | Depends on | If Garmin changes the web services |
|---|---|---|
| Counting water, undo, goal, reminders | Only the watch and the SDK | **Keeps working** |
| Sending and reading water and goal | Web services outside the SDK | Can change or stop |
| Garmin login (`update-login.cmd`) | Web services and the unofficial `garminconnect` Python library | Can change or stop |

Use the sync at your own risk. This project is not made, approved or supported by Garmin.

## How to use it

| You want to | Do this |
|---|---|
| Add water | Tap **+250**, **+500** or **+750**. The upper button adds 250 ml |
| Undo | Tap the round arrow |
| Open the settings | Tap the sliders, or swipe up |
| Sync now | Tap the text at the top of the screen |
| Add water from a reminder | Choose +250, +500 or +750 ml in the reminder |

The small bell shows the time until the next reminder.

### Settings

| Setting | Choices |
|---|---|
| Daily goal | 1000 to 5000 ml |
| Reminders | On or off, every 30 minutes to 4 hours, first and last hour |
| Garmin sync | Enter the code, or stop the sync. Shown only in an app built with a login |
| Logs | Off by default. Helps to find problems. Never contains your login |
| About | Version and speed test |

![Settings](docs/menus.png)

## What you need

- A Garmin Venu 3 and its USB cable
- Windows
- [Garmin Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/): install the SDK
  Manager, then download an SDK **and the Venu 3 device**
- Java (tested with JDK 21), with the `JAVA_HOME` variable set for the whole system
- Git
- Python 3, only for Garmin sync and the helper scripts

### Prepare the folders

Some files are secret or belong to your PC, so they are **not** in this repository.
You create them once. The result looks like this:

```
garmin\
├── developer_key.der          your signing key (secret)
├── water-sync-test\
│   └── garmin-test\           Python tools used by the scripts
└── garmin-water-tracker\      this repository
    ├── update-login.cmd
    └── resources-sync\
        └── sync_box.json      the login file (secret when filled)
```

**1. Download the project.** In PowerShell:

```powershell
mkdir garmin
cd garmin
git clone https://github.com/ECartman/garmin-water-tracker.git
cd garmin-water-tracker
```

Run all the next commands from this `garmin-water-tracker` folder.

**2. Create an empty login file.** Without it, the app does not compile.

```powershell
Set-Content resources-sync\sync_box.json '{}'
```

**3. Create your signing key.** In Visual Studio Code, install the *Monkey C* extension,
press `Ctrl+Shift+P` and run **Monkey C: Generate a Developer Key**. Save it as
`developer_key.der` in the `garmin` folder, **next to** this project and not inside it.
Keep a private backup.

**4. Create the Python tools** (only for sync and the helper scripts):

```powershell
python -m venv ..\water-sync-test\garmin-test
..\water-sync-test\garmin-test\Scripts\python.exe -m pip install garminconnect cryptography
```

The folder names must be exactly these, because the scripts look for them there.

## Install without Garmin sync

**1. Compile:**

```powershell
$java = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine')
$sdk = (Get-Content "$env:APPDATA\Garmin\ConnectIQ\current-sdk.cfg").Trim()
& "$java\bin\java.exe" -jar "$sdk\bin\monkeybrains.jar" -f monkey.jungle -d venu3 -y ..\developer_key.der -r -o bin\WaterTracker.prg
```

It must end with `BUILD SUCCESSFUL`.

**2. Copy it to the watch:** connect the watch by USB, and copy `bin\WaterTracker.prg` to
the folder `GARMIN\Apps` on the watch.

**3.** Unplug the watch and open **Water Tracker**.

## Install with Garmin sync

### How it works

```mermaid
flowchart LR
    A[Your Garmin email<br/>and password] --> B[Script on your PC]
    B --> C[sync_box.json<br/>encrypted login]
    B --> D[16-digit code<br/>shown one time]
    C --> E[Compile:<br/>the login goes inside the app]
    E --> F[Watch]
    D -->|you type it| F
    F --> G[Garmin Connect]
```

- Your password is **not** saved. The script uses it once to get a login token from Garmin.
- The token is encrypted in `resources-sync\sync_box.json`. Only the 16-digit code opens it.
- The code is **not** in the file and **not** in the app. You type it on the watch one time.
- The watch then saves the token again, encrypted with a key made for that watch.

### Easy way: one script does everything

1. Double-click `update-login.cmd`. It checks the tools and makes a test build first.
2. Type your Garmin email and password. The password stays hidden while you type. If your
   account uses two-step login, type that code too.
3. **Write down the 16-digit pairing code.** It is shown only once.
4. The script creates the secret file, compiles the app with it, and then empties the
   secret file. The new app is `bin\with-login\WaterTracker.prg`, and its folder opens.
5. Connect the watch and copy that `WaterTracker.prg` to `GARMIN\Apps`. Replace the old file.
6. Unplug the watch and open the app. Tap **Tap to pair** and type the code.
7. Add a drink and wait until the watch shows **Synced**.
8. Go back to the script window and type `DELETE`. This removes the app with your login
   from the PC. **Do not do it earlier:** the watch needs the file first.

### Manual way: make the secret file and compile it yourself

**1. Make the secret file:**

```powershell
..\water-sync-test\garmin-test\Scripts\python.exe tools\setup_sync.py
```

It asks for your Garmin login, writes `resources-sync\sync_box.json`, and shows the
16-digit pairing code. Write the code down.

**2. Compile with the secret inside.** The compiler always puts
`resources-sync\sync_box.json` in the app, so the command is the same as before. Only the
output folder is different, so you do not mix the two apps:

```powershell
$java = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine')
$sdk = (Get-Content "$env:APPDATA\Garmin\ConnectIQ\current-sdk.cfg").Trim()
mkdir bin\with-login -Force
& "$java\bin\java.exe" -jar "$sdk\bin\monkeybrains.jar" -f monkey.jungle -d venu3 -y ..\developer_key.der -r -o bin\with-login\WaterTracker.prg
```

**3. Empty the secret file again**, so your next build does not contain your login:

```powershell
Set-Content resources-sync\sync_box.json '{}'
```

**4.** Copy `bin\with-login\WaterTracker.prg` to `GARMIN\Apps`, open the app and type the code.

**5.** When the watch shows **Synced**, delete the app with your login from the PC:

```powershell
Remove-Item bin\with-login -Recurse
```

### When the watch says "Sign in again"

![Sign in again](docs/sign-in-again.png)

Garmin ended the login. Your water stays saved on the watch. Run `update-login.cmd` again,
copy the new app and type the new code. The saved water is sent after that.

## Keep your login safe

| Never share or upload | Why |
|---|---|
| `resources-sync\sync_box.json`, when it is not `{}` | Contains your encrypted login |
| `bin\with-login\WaterTracker.prg` | Contains the same encrypted login |
| The 16-digit code | It opens the login |
| `developer_key.der` | Signs apps in your name |

Git ignores these files, but always check before you send a file to somebody.

**If you think somebody has your login:** change your Garmin password **and** choose to sign
out on all devices. Then run `update-login.cmd` again.

## Problems and solutions

| Problem | Solution |
|---|---|
| `Could not resolve sync_box.json` | Create the empty file: step 2 of [Prepare the folders](#prepare-the-folders) |
| `FAILED: Java was not found` | Install Java and set `JAVA_HOME` |
| `FAILED: Garmin SDK was not found` | Open the SDK Manager and download an SDK |
| `FAILED: Signing key was not found` | Put `developer_key.der` next to the project folder |
| `The system cannot find the path specified` | Create the Python tools: step 4 of [Prepare the folders](#prepare-the-folders) |
| `Login failed` | Check your email and password. **Do not keep trying:** Garmin can block repeated logins for some time |
| `Wrong code` on the watch | Type the code again. If you lost it, run `update-login.cmd` again |
| The sync stopped and a new login does not help | Garmin may have changed its web services. See [Important: Garmin can break the sync](#important-garmin-can-break-the-sync). The rest of the app still works |
| `No connection` | Bring the phone close and check Bluetooth. The water is sent later |

## For developers

| Path | What it is |
|---|---|
| `source` | The app, in Monkey C |
| `source-live`, `resources-sync` | Real Garmin addresses and the login file |
| `source-mock`, `resources-mock` | Local test server addresses and a **fake** login |
| `tools` | Python scripts |

- **Test without a Garmin account:** compile with `-f mock.jungle`, start
  `python tools\mock_garmin.py`, and run the app in the simulator. The pairing code of the
  fake login is `1234567890123456`. In the simulator, turn off
  *Settings > Use Device HTTPS Requirements*.
- **New version:** `new-version.cmd` raises the version number, compiles
  `bin\WaterTracker.prg` and commits **all** changed files. It stops if a login is still in
  `sync_box.json`.
- `tools\render_water.py` makes the water pictures. It needs `numpy` and `pillow`.

## Author

Eduardo Vindas

## License

Copyright © 2026 Eduardo Vindas Cordoba.

This app is under the [Mozilla Public License 2.0](LICENSE). In short: you can use it in any program, also in closed and commercial ones. If you distribute changed versions of these files, you must share the source code of those files under the same license.
