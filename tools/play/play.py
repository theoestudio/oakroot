#!/usr/bin/env python3
"""Open a mirrored build of Oakroot on Hyprland workspace 10 for hands-on or bot playtesting.

  tools/play/play.py build --rev HEAD --name hand
  tools/play/play.py start --name hand --player /tmp/oakroot-play/hand-player --save fresh --seed 1 --limit 150
  tools/play/play.py stop  --name hand

The mirrored window uses class "Oakroot Play" on workspace 10 with no_initial_focus/no_focus
and the Dummy audio driver so it cannot disturb Nate's desktop or active window.
"""
import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
BASE = Path("/tmp/oakroot-play")
CLASS = "Oakroot Play"
RULE_NAME = "oakroot-play"
WORKSPACE = "10"


def sh(*cmd, **kw):
    return subprocess.run(list(map(str, cmd)), check=True, text=True, **kw)


def hypr(lua: str) -> None:
    r = subprocess.run(["hyprctl", "eval", lua], capture_output=True, text=True)
    if r.returncode or "error" in r.stdout.lower():
        sys.exit(f"error: hyprctl eval failed: {r.stdout}{r.stderr}")


def rule(on: bool, w: int = 1280, h: int = 720) -> None:
    hypr(
        f'hl.window_rule({{ name = "{RULE_NAME}", match = {{ class = "^({CLASS})$" }}, '
        f'enabled = {"true" if on else "false"}, '
        f'workspace = "{WORKSPACE} silent", no_initial_focus = true, no_focus = true, '
        f'float = true, size = {{{w}, {h}}}, '
        'suppress_event = "activate activatefocus fullscreen maximize" })'
    )


def _patch_file(path: Path, old: str, new: str, label: str) -> None:
    src = path.read_text()
    if old not in src:
        sys.exit(f"error: failed to patch {label} in {path}: pattern not found")
    path.write_text(src.replace(old, new, 1))


def build(a) -> None:
    tree = BASE / a.name / "tree"
    shutil.rmtree(tree, ignore_errors=True)
    tree.mkdir(parents=True)

    if a.rev == "WORKTREE":
        files = subprocess.run(
            ["git", "-C", REPO, "ls-files", "-co", "--exclude-standard"],
            capture_output=True, text=True, check=True,
        ).stdout.splitlines()
        for rel in files:
            src = REPO / rel
            if src.is_file():
                dst = tree / rel
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src, dst)
    else:
        archive = subprocess.Popen(["git", "-C", REPO, "archive", a.rev], stdout=subprocess.PIPE)
        sh("tar", "-x", "-C", tree, stdin=archive.stdout)
        if archive.wait():
            sys.exit(f"error: no such git revision {a.rev}")

    godot_cache = REPO / ".godot"
    if godot_cache.is_dir():
        sh("cp", "-a", "--reflink=auto", godot_cache, tree / ".godot")
    for f in subprocess.run(
        ["git", "-C", REPO, "ls-files", "-o", "-i", "--exclude-standard", "--", "*.import"],
        capture_output=True, text=True, check=True,
    ).stdout.splitlines():
        src = REPO / f
        dst = tree / f
        if src.is_file() and dst.parent.is_dir():
            shutil.copy2(src, dst)

    play_dir = tree / "scripts/play"
    play_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(HERE / "play_driver.gd", play_dir / "play_driver.gd")
    if (HERE / "play_bot.gd").is_file():
        shutil.copy2(HERE / "play_bot.gd", play_dir / "play_bot.gd")

    _patch_file(
        tree / "scripts/core/burrow.gd",
        "static func now_unix() -> float:\n\treturn Time.get_unix_time_from_system()",
        "static func now_unix() -> float:\n\treturn float(Engine.get_meta(&\"play_now_unix\")) if Engine.has_meta(&\"play_now_unix\") else Time.get_unix_time_from_system()",
        "Burrow.now_unix virtual clock",
    )

    proj = tree / "project.godot"
    _patch_file(proj, 'config/name="Oakroot"', f'config/name="{CLASS}"', "project name")
    _patch_file(
        proj,
        'Screen="*res://scripts/screen.gd"',
        'Screen="*res://scripts/screen.gd"\nPlayDriver="*res://scripts/play/play_driver.gd"',
        "PlayDriver autoload",
    )
    _patch_file(
        proj,
        "[display]\n\nwindow/size/viewport_width=1280",
        "[display]\n\nwindow/size/mode=0\nwindow/size/no_focus=true\nwindow/size/viewport_width=1280",
        "window no_focus setting",
    )

    subprocess.run(
        ["godot", "--headless", "--import", "--path", str(tree)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120,
    )
    rev = (
        "worktree"
        if a.rev == "WORKTREE"
        else sh("git", "-C", REPO, "rev-parse", "--short", a.rev, capture_output=True).stdout.strip()
    )
    (BASE / a.name / "rev").write_text(rev)
    print(f"built {rev} in {tree}")


def _parse_res(s: str) -> tuple[int, int]:
    parts = s.lower().split("x")
    if len(parts) != 2:
        sys.exit(f"error: expected WxH resolution, got {s!r}")
    return int(parts[0]), int(parts[1])


def _launch(a, bot_env: dict[str, str] | None = None) -> tuple[subprocess.Popen, Path, Path, str]:
    root = BASE / a.name
    if not (root / "tree/project.godot").is_file():
        sys.exit(f"error: mirror {root / 'tree'} not built yet; run build first")

    w, h = _parse_res(a.resolution)
    rec, home = root / "rec", root / "home"
    shutil.rmtree(home, ignore_errors=True)
    if rec.exists():
        rec.rename(root / f"rec-{time.strftime('%m%d-%H%M%S')}")

    user_dir = home / "godot/app_userdata" / CLASS
    user_dir.mkdir(parents=True)
    if a.save != "fresh":
        save_src = Path(a.save)
        if not save_src.is_file():
            sys.exit(f"error: save file not found: {save_src}")
        (user_dir / "save.json").write_text(save_src.read_text())

    player = Path(a.player).resolve() if getattr(a, "player", "") else (root / "bot-player")
    rec.mkdir(parents=True)
    player.mkdir(parents=True, exist_ok=True)
    for old in ("ipc", "shots"):
        shutil.rmtree(player / old, ignore_errors=True)
    for old in ("clock", "notebook.md"):
        (player / old).unlink(missing_ok=True)
    if not bot_env:
        shutil.copy2(HERE / "game", player / "game")
        os.chmod(player / "game", 0o755)
        (player / "limit").write_text(str(a.limit))

    rule(True, w, h)
    env = dict(
        os.environ,
        XDG_DATA_HOME=str(home),
        PLAY_DIR=str(player),
        PLAY_REC=str(rec),
        PLAY_SEED=str(a.seed),
        PLAY_VIEW_W=str(w),
        PLAY_VIEW_H=str(h),
        WAYLAND_DISPLAY="",
    )
    if bot_env:
        env.update(bot_env)

    game = subprocess.Popen(
        [
            "nice", "-n", "10", "godot",
            "--path", str(root / "tree"),
            "--display-driver", "x11",
            "--audio-driver", "Dummy",
            "--windowed",
            "--resolution", f"{w}x{h}",
            "--max-fps", "60",
            "--disable-vsync",
        ],
        env=env,
        stdout=open(rec / "godot.log", "w"),
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    watch = subprocess.Popen(
        [
            "bash", "-c",
            f'p=; while kill -0 {game.pid} 2>/dev/null; do '
            f'n=$(hyprctl activewindow -j | jq -r \'.class // "none"\'); '
            f'[ "$n" != "$p" ] && echo "$(date +%T) $n" >> "{rec}/focus.log"; p=$n; sleep 0.5; done',
        ],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    (root / "pids").write_text(f"{game.pid} {watch.pid}")

    for _ in range(240):
        if (player / "ipc/ready").exists():
            break
        if game.poll() is not None:
            rule(False)
            sys.exit(f"error: the game exited unexpectedly, see {rec / 'godot.log'}")
        time.sleep(0.25)
    else:
        stop(a)
        sys.exit(f"error: the game never came up within 60s, see {rec / 'godot.log'}")

    clients = json.loads(sh("hyprctl", "clients", "-j", capture_output=True).stdout)
    win = [c for c in clients if c.get("class") == CLASS]
    print([(c.get("class"), c.get("workspace", {}).get("id"), c.get("size"), c.get("xwayland")) for c in win])
    if game.poll() is None:
        if not win or win[0].get("workspace", {}).get("id") != int(WORKSPACE):
            stop(a)
            sys.exit("error: the window was not placed on workspace 10, closed it")
    return game, rec, player, (root / "rev").read_text() if (root / "rev").exists() else a.name


def start(a) -> None:
    _game, _rec, player, _rev = _launch(a)
    print(f"ready: {player / 'game'}")


def stop(a) -> None:
    root = BASE / a.name
    if (root / "pids").exists():
        for pid in map(int, (root / "pids").read_text().split()):
            try:
                os.killpg(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        (root / "pids").unlink()
    time.sleep(1.0)
    clients = json.loads(sh("hyprctl", "clients", "-j", capture_output=True).stdout)
    if not [c for c in clients if c.get("class") == CLASS]:
        rule(False)
    print("stopped")


def bot(a) -> None:
    bot_env = {
        "PLAY_BOT": a.bot,
        "PLAY_TARGET": a.target,
        "PLAY_SPEED": str(a.speed),
        "PLAY_MAX": str(a.max),
        "PLAY_MAX_ATTEMPTS": str(a.max_attempts),
        "PLAY_ENDLESS_CHECK": "1" if (a.endless_check and a.target == "endgame") else "0",
    }
    game, rec, _player, rev = _launch(a, bot_env)
    rc = 0
    try:
        rc = game.wait(timeout=900)
    except subprocess.TimeoutExpired:
        print("error: bot timed out after 900s wall time", file=sys.stderr)
        rc = 1
    finally:
        stop(a)

    (rec / "meta.json").write_text(
        json.dumps(
            {
                "rev": rev,
                "bot": a.bot,
                "seed": a.seed,
                "target": a.target,
                "speed": a.speed,
                "max": a.max,
                "exit_code": rc,
            },
            indent=2,
        )
    )
    out = (
        Path(a.out)
        if a.out
        else Path("/scratch/oakroot/play/bot") / f"{time.strftime('%m%d-%H%M%S')}-{a.name}-{a.bot}"
    )
    cmd = [sys.executable, str(HERE / "bot_report.py"), str(rec), "--out", str(out)]
    if a.no_history:
        cmd.append("--no-history")
    rep = subprocess.run(cmd)
    sys.exit(rep.returncode if rc == 0 else (rep.returncode or rc))


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    for name, fn in (("build", build), ("start", start), ("stop", stop), ("bot", bot)):
        q = sub.add_parser(name)
        q.set_defaults(fn=fn)
        q.add_argument("--name", required=True)
        q.add_argument("--rev", default="HEAD")
        if name in ("start", "bot"):
            q.add_argument("--save", default="fresh")
            q.add_argument("--seed", type=int, default=1)
            q.add_argument("--limit", type=int, default=250)
            q.add_argument("--resolution", default="1280x720")
        if name == "start":
            q.add_argument("--player", required=True)
        if name == "bot":
            q.add_argument("--bot", choices=["careful", "casual"], default="careful")
            q.add_argument("--target", default="endgame", help="endgame or levels:N")
            q.add_argument("--speed", type=float, default=8.0)
            q.add_argument("--max", type=float, default=3600.0, help="max virtual game seconds")
            q.add_argument("--max-attempts", type=int, default=6, help="max retries on a level")
            q.add_argument("--no-endless-check", dest="endless_check", action="store_false")
            q.add_argument("--out", default="")
            q.add_argument("--no-history", action="store_true")
    args = p.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
