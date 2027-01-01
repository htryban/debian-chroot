# Debian Lite (no root)

Runs [Claude Code](https://docs.anthropic.com/en/docs/claude-code) in Debian on an Android phone that **isn't rooted**. It uses the Termux app and [proot-distro](https://github.com/termux/proot-distro) in place of the chroot, and wireless debugging in place of root.

If your phone is rooted, use the [Debian Chroot module](../README.md) instead: it is faster and can do more.

## What works

| | Debian Chroot (root) | Debian Lite |
| --- | --- | --- |
| Claude Code, git, SSH, scripting, coding | Yes | Yes, slower with many files or processes |
| Install and remove apps, grant permissions | Yes | Yes, after [pairing](#3-let-claude-run-android-commands-optional) |
| Settings, logs, screenshots, taps | Yes | Most of them, after pairing |
| Other apps' private data | Yes | No |
| System files, root modules, LSPosed modules | Yes | No |
| Survives a reboot | Yes | Yes, but turn wireless debugging back on yourself |

**Status:** new. The installer, commands and Claude Code were tested in a Termux environment without root on Android 16. Pairing and `keep-alive` have not been tried on an unrooted phone yet, so please [report](../../../issues) problems.

## Requirements

- A 64-bit phone (arm64; x86_64 is untested) with about 2.5 GB free
- Android 11 or newer for the `android` command. Claude Code itself doesn't need it.
- [Termux from F-Droid](https://f-droid.org/en/packages/com.termux/) or [from GitHub](https://github.com/termux/termux-app/releases). The Google Play version is not supported.
- A Claude account

## Setup

### 1. Install

Open Termux and run:

```sh
curl -fLO https://github.com/htryban/debian-chroot/releases/download/lite-v1.0/debian-lite.sh
bash debian-lite.sh
```

It updates Termux's packages, installs Debian and Claude Code, and adds the commands below. Keep Termux open until it says **Done**.

If you want Claude to reach your photos, downloads and other shared files at `/sdcard`, also run `termux-setup-storage` and allow access.

### 2. Start Claude

```sh
claude
```

Sign in the first time. If the browser doesn't open by itself, copy the link Claude shows into your browser, then paste the code back.

Claude starts in `~/phone`, which has a `CLAUDE.md` telling it where it is running and what it can't do. Edit it to suit you.

### 3. Let Claude run Android commands (optional)

This connects the phone to itself over wireless debugging. You need to be on Wi-Fi.

1. In **Settings > About phone**, tap **Build number** seven times to unlock Developer options.
2. In **Developer options**, turn on **Wireless debugging** and open it.
3. Put Settings and Termux side by side in split screen. The pairing code stops working if you leave its screen.
4. In Termux, run `phone-adb`.
5. In Settings, tap **Pair device with pairing code**, and type the port and code into Termux.

Check it with `android "getprop ro.product.model"`, which should print your phone's model.

You normally pair once (Android can drop a pairing that goes unused for a week). After a reboot, or if Android turns wireless debugging off, turn it back on: the commands find the new port themselves.

### 4. Stop Android from closing it (recommended)

Android kills apps that run many processes, which shows up as `[Process completed (signal 9)]`. Once paired, run:

```sh
phone-adb keep-alive
```

This turns off Android's child process limit (Android 12L and newer) and exempts Termux from battery optimization. `phone-adb keep-alive off` undoes both. The process limit applies to every app, not just Termux.

Not paired? On Android 14 and newer, turn on **Developer options > Disable child process restrictions**, and set Termux's battery use to **Unrestricted**. Some phone makers have extra battery settings of their own.

## Commands

| Command | Where | What it does |
| --- | --- | --- |
| `claude [args...]` | Termux | Starts Claude Code in Debian |
| `deb [command...]` | Termux | Opens a Debian shell, or runs a command in it and stays there |
| `android "<cmd>"` | Both | Runs an Android command as the `shell` user, for example `android "pm list packages"` |
| `phone-adb` | Both | Connects, or pairs the first time. Also `pair`, `status`, `keep-alive [off]`, `forget` |

`deb` and `claude` hold a Termux wake lock so work continues with the screen off. Release it from Termux's notification when you're done, since it uses battery.

## Safety

- Once paired, Claude can install and remove apps, change settings, read the screen and tap on it. Skip step 3 if you only want Claude for coding.
- Other programs you run in Termux can use the same connection. `phone-adb forget`, then removing the entry under **Wireless debugging > Paired devices**, ends it.
- Debian is not a sandbox: programs in it can also reach Termux's files and, if you allowed it, `/sdcard`.

## Updating and removing

- **Claude Code** updates itself. `claude update` does it straight away.
- **Debian Lite:** download the newer `debian-lite.sh` and run it again. Your Debian system, projects and sign-in are kept.
- **Remove it:** this deletes Debian and **everything in it, including `~/phone`**:

  ```sh
  proot-distro remove debian-lite
  rm $PREFIX/bin/{deb,claude,android,phone-adb} ~/.phone-adb
  ```

  If you used `keep-alive`, run `phone-adb keep-alive off` first. Uninstalling Termux also removes everything.

## Problems

| You see | Try |
| --- | --- |
| `could not reach the Termux package servers` | `termux-change-repo`, pick another mirror, run the script again |
| `android: not connected` | Turn on Wireless debugging, then `phone-adb`. Still failing: `phone-adb pair` |
| `[Process completed (signal 9)]` | [Step 4](#4-stop-android-from-closing-it-recommended) |
| Everything feels slow | proot intercepts every system call. Keep big builds and searches out of `/sdcard`, or use a computer over SSH |
| `id` says `root` | That is proot pretending. There is no real root |

## License

GPLv3, the same as the rest of this repository. See [License](../README.md#license).
