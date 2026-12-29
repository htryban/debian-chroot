"""Start Claude Code in ReTerminal and open its Remote Control session in the Claude app.

If Claude is already running in ReTerminal, that session is opened instead of starting another,
unless the first argument is "new" (start another one in its own ReTerminal session) or "resume"
(the same, but continue the latest conversation that isn't open already). "exit" closes every session,
and ReTerminal too unless something else is still running in it.
Runs as root inside the Debian chroot. Log: /root/.cache/claude-launcher.log
Testing: DRY=1 opens and closes nothing and stays in the foreground; RK_PID=<pid> stands in for ReTerminal;
KEEP=<pid> is spared by "exit".
"""
import fcntl, glob, json, os, re, shlex, signal, subprocess, sys, termios, time

DRY = os.environ.get("DRY") == "1"
MODE = sys.argv[1] if len(sys.argv) > 1 else "open"
TERMINAL = "com.rk.terminal"
SHELLS = {"sh", "bash", "mksh"}


def log(*a):
    print(time.strftime("%F %T"), *a, flush=True)


def android(*args):
    return subprocess.run(["android", shlex.join(args)], stdin=subprocess.DEVNULL,
                          capture_output=True, text=True).stdout.strip()


def fail(msg):
    log("FAILED:", msg)
    if not DRY:
        android("cmd", "notification", "post", "-t", "Claude Session", "claude-launcher", msg)
    sys.exit(1)


def stat(pid):
    """/proc/<pid>/stat fields from 'state' on: [1]=ppid [4]=tty [5]=foreground pgid [19]=start."""
    try:
        with open(f"/proc/{pid}/stat") as f:
            return f.read().rpartition(")")[2].split()
    except OSError:
        return None


def terminal_pid():
    if os.environ.get("RK_PID"):
        return int(os.environ["RK_PID"])
    out = android("pidof", TERMINAL).split()
    return int(out[0]) if out else None


def inside(pid, root):
    while pid and pid > 1:
        if pid == root:
            return True
        s = stat(pid)
        pid = int(s[1]) if s else 0
    return False


def sessions(root=None):
    """Live interactive Claude sessions, newest first; only those under the terminal if root is given."""
    found = []
    for path in glob.glob("/root/.claude/sessions/*.json"):
        try:
            with open(path) as f:
                d = json.load(f)
            s = stat(d["pid"])
        except (OSError, ValueError, KeyError):
            continue
        # Comparing start times rules out stale files whose pid was reused.
        if s and s[19] == str(d.get("procStart")) and d.get("kind") == "interactive" \
                and (root is None or inside(d["pid"], root)):
            found.append(d)
    return sorted(found, key=lambda d: d.get("startedAt", 0), reverse=True)


def resume_command():
    """Command that continues the newest conversation that isn't open now, or None."""
    # Conversations belong to a folder: use the one a login shell, and so `claude`, starts in.
    home = subprocess.run(["bash", "-lic", "pwd -P"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True, start_new_session=True).stdout.split("\n")[-2]
    live = {d.get("sessionId") for d in sessions()}
    folder = "/root/.claude/projects/" + re.sub(r"[^A-Za-z0-9]", "-", home)
    for path in sorted(glob.glob(folder + "/*.jsonl"), key=os.path.getmtime, reverse=True):
        sid = os.path.basename(path)[:-len(".jsonl")]
        if sid in live or not re.fullmatch(r"[0-9a-f-]{36}", sid):
            continue
        typed = prompted = False  # skip scripted runs and conversations without any prompt
        with open(path) as f:
            for line in f:
                try:
                    d = json.loads(line)
                except ValueError:
                    continue
                typed = typed or d.get("entrypoint") == "cli"
                prompted = prompted or d.get("type") == "last-prompt"
                if typed and prompted:
                    # An idle prompt may be in another folder. In Android's own shell cd fails, harmlessly.
                    return f"cd {shlex.quote(home)} 2>/dev/null; claude --resume {sid}"
    return None


def idle_tty(root):
    """The pty of a shell under the terminal that is sitting at its prompt."""
    for p in filter(str.isdigit, os.listdir("/proc")):
        s = stat(p)
        if not s or int(s[4]) == 0 or s[5] != p or not inside(int(p), root):
            continue
        try:
            with open(f"/proc/{p}/comm") as f:
                if f.read().strip() in SHELLS:
                    return "/dev/pts/%d" % os.minor(int(s[4]))
        except OSError:
            pass
    return None


def type_into(tty, text):
    fd = os.open(tty, os.O_RDWR | os.O_NOCTTY)
    try:
        for b in text.encode():
            fcntl.ioctl(fd, termios.TIOCSTI, bytes([b]))
    finally:
        os.close(fd)


def wait_for(fn, seconds, step=0.3):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        r = fn()
        if r:
            return r
        time.sleep(step)
    return None


def show_terminal():
    if not DRY:
        android("am", "start", "-a", "android.intent.action.MAIN", "-c",
                "android.intent.category.LAUNCHER", "-n",
                TERMINAL + "/.ui.activities.terminal.MainActivity")


def terminal_windows():
    """Visible ReTerminal windows, topmost first: (is_dialog, left, top, right, bottom)."""
    found = []
    for block in re.split(r"\n  Window #", android("dumpsys", "window", "windows"))[1:]:
        if TERMINAL + "/" not in block.split("\n", 1)[0] or "mViewVisibility=0x0 " not in block:
            continue
        ty = re.search(r" ty=(\w+)", block)
        frame = re.search(r" frame=\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]", block)
        if ty and frame and ty[1] in ("APPLICATION", "BASE_APPLICATION"):
            found.append((ty[1] == "APPLICATION", *map(int, frame.groups())))
    return found


def add_terminal_session():
    """Press ReTerminal's + button, then "Android". ReTerminal 1.2.0 has no other way in."""
    def dialog():
        return next((w for w in terminal_windows() if w[0]), None)

    def steady_dialog():  # it may still be moving, e.g. while the keyboard closes
        first = dialog()
        time.sleep(0.2)
        return first if first and first == dialog() else None

    density = int(re.findall(r"density: (\d+)", android("wm", "density"))[-1]) / 160
    bar = re.search(r"type=statusBars frame=\[\d+,\d+\]\[\d+,(\d+)\]", android("dumpsys", "window"))
    for _ in range(2):  # the first tap only closes the side drawer if that was open
        main_window = wait_for(lambda: next((w for w in terminal_windows() if not w[0]), None), 5)
        if not main_window:
            return False
        _, _, top, right, _ = main_window
        y = max(top, int(bar[1]) if bar else 0) + 32 * density  # middle of the 64dp toolbar
        android("input", "tap", str(round(right - 28 * density)), str(round(y)))
        box = wait_for(steady_dialog, 3, 0.1)
        if box:
            _, left, top, right, bottom = box
            log("adding a ReTerminal session")
            # Two equal rows, Alpine above Android
            android("input", "tap", str((left + right) // 2), str(round(bottom - (bottom - top) / 4)))
            return True
    return False


def open_in_app(sid):
    if not re.fullmatch(r"(session|cse)_[A-Za-z0-9]+", sid):
        fail("Unexpected session ID")
    url = "https://claude.ai/code/" + sid
    log("opening", url)
    if not DRY:
        log(android("am", "start", "-a", "android.intent.action.VIEW", "-d", url,
                    "-p", "com.anthropic.claude"))


def busy_in_terminal(root):
    """Name of something in the terminal other than shells waiting at a prompt, or None."""
    below = {}
    for p in map(int, filter(str.isdigit, os.listdir("/proc"))):
        s = stat(p)
        if s and s[0] != "Z" and p != root and inside(p, root):
            below[p] = s
    parents = {int(s[1]) for s in below.values()}
    for p, s in below.items():
        try:
            with open(f"/proc/{p}/comm") as f:
                name = f.read().strip()
            with open(f"/proc/{p}/cmdline") as f:
                args = f.read().rstrip("\0 ").split("\0")[1:]
        except OSError:
            continue  # just exited
        if name not in SHELLS:
            return name
        # The innermost shell must be in the foreground and not running a script.
        if p not in parents and (s[2] != s[5] or any(not re.fullmatch(r"-[li]+", a) for a in args)):
            return name
    return None


def close_terminal():
    """Close ReTerminal if only idle prompts are left. Returns what to tell the user about it."""
    root = terminal_pid()
    if not root:
        return ""
    # A shell needs a moment to get back to its prompt after Claude exits.
    if not wait_for(lambda: not busy_in_terminal(root), 3):
        busy = busy_in_terminal(root)
        if busy:
            return f"ReTerminal left open: {busy} is still running"
    if not DRY:
        android("am", "force-stop", "--user", "0", TERMINAL)
        if not wait_for(lambda: not terminal_pid(), 5):
            return "ReTerminal didn't close"
    return "ReTerminal closed"


def exit_all():
    """Close every interactive session as if by its own exit. The app shows the last line printed."""
    def open_now():
        return {d["pid"] for d in sessions() if str(d["pid"]) != os.environ.get("KEEP")}

    pids = open_now()
    for pid in [] if DRY else pids:
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
    left = 0 if DRY or wait_for(lambda: not pids & open_now(), 15) else len(pids & open_now())
    if left:
        return print(f"{left} of {len(pids)} Claude sessions didn't close")
    if pids:
        done = "Closed 1 Claude session" if len(pids) == 1 else f"Closed {len(pids)} Claude sessions"
    else:
        done = "No Claude sessions were running"
    print(". ".join(filter(None, (done, close_terminal()))))


def main():
    command = "claude"
    if MODE == "resume":
        command = resume_command() or fail("There is no earlier conversation to resume.")
    root = terminal_pid()
    running = sessions(root) if root else []
    for d in running if MODE == "open" else []:
        if d.get("bridgeSessionId"):
            log("already running, pid", d["pid"])
            return open_in_app(d["bridgeSessionId"])
    before = {d["pid"] for d in running}
    show_terminal()
    if running and MODE == "open":
        fail("Claude is running without Remote Control. Type /remote-control in the terminal.")

    root = wait_for(terminal_pid, 20) or fail("ReTerminal didn't open.")
    tty = wait_for(lambda: idle_tty(root), 2 if running else 20)
    if not tty and not DRY and add_terminal_session():
        tty = wait_for(lambda: idle_tty(root), 15)
    if not tty:
        fail("Couldn't open a new session in ReTerminal.")
    time.sleep(1)  # let a new shell finish drawing its prompt
    log("typing into", tty, command)
    type_into(tty, f"\x15{command}\r")  # Ctrl-U clears anything half typed

    def bridged():
        return next((d["bridgeSessionId"] for d in sessions(root)
                     if d.get("bridgeSessionId") and d["pid"] not in before), None)

    sid = wait_for(bridged, 90) or fail("Claude started, but its remote session didn't connect.")
    time.sleep(1)
    open_in_app(sid)


if MODE == "exit":
    exit_all()
    sys.exit()
if not DRY:
    if os.fork():
        os._exit(0)  # the app waits only for this; the rest carries on by itself
    os.setsid()
    os.makedirs("/root/.cache", exist_ok=True)
    null = os.open("/dev/null", os.O_RDONLY)
    out = os.open("/root/.cache/claude-launcher.log", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.dup2(null, 0), os.dup2(out, 1), os.dup2(out, 2)
lock = open("/tmp/claude-launcher.lock", "w")
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except OSError:
    sys.exit(0)  # a second tap while the first is still working
main()
