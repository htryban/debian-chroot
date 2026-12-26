# Changelog

## v1.2

### What's new
- **New icon.** Shown on the module's action shortcut and in the README.

No changes to how the module works.

### Upgrading
Install this zip from your root manager and reboot. Your root filesystem at `/data/local/debian` and your `config.sh` are kept.

## v1.1

### What's new
- **Works without curl.** Stock Android on some phones (Pixel) has no `curl`, so `deb-bootstrap` failed at the first download. It now falls back to busybox `wget`.
- **Checksum checked twice on that path.** Busybox `wget` doesn't validate TLS certificates, so once Debian's own `curl` is installed, `deb-bootstrap` downloads the image checksum again over a validated connection and stops if it doesn't match.
- **Update checks.** Root managers can now tell you when a new version is out.
- **License.** Now GPLv3.

### Upgrading
Install this zip from your root manager and reboot. Your root filesystem at `/data/local/debian` and your `config.sh` are kept.

## v1.0

### What it does
- **`deb` and `claude` commands.** Open a Debian shell, or start Claude Code inside it, from any terminal app with root.
- **`deb-bootstrap`.** Downloads the official Debian image, checks it and sets it up for Android (DNS, apt networking, the `android` helper, packages and Claude Code).
- **Cleaner sessions.** A clean environment, the phone's time zone instead of UTC, a UTF-8 locale, and arguments that keep their quoting.
- **Setup notes.** The README explains each step needed to run Claude Code cleanly in the chroot.

### Install
Install this zip from your root manager and reboot. If you have the earlier `debshell` module, it is replaced on that reboot. An existing root filesystem at `/data/local/debian` is used as is.
