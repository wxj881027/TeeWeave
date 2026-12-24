"""用隔离开发实例检查管理插件的授权、调参、搜索和退回原版。"""
import argparse
import hashlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import socket
import tempfile
import uuid

from PIL import Image

from client_smoke import ROOT, install_backend, prepare, run_client
from settings_smoke import capture, wait_for, install_touch, open_console


def manager(build, driver):
    root = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="manager-"))
    work = root / driver
    print("Manager:", work, flush=True)
    pipe = "TeeWeaveTest" + uuid.uuid4().hex
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as executor:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        for src in (ROOT / "teeweave/examples").glob("*.luau"):
            enabled = int(src.name in ("mini_view.luau", "comet.luau"))
            (mods / src.name).write_bytes(f"-- default={enabled}\n".encode() + src.read_bytes())
        shutil.copy2(ROOT / "teeweave/plugins/mod_center.luau", mods)
        build_id = (build / "teeweave/generated/build-id.txt").read_text().strip()
        install_backend(build, work, env, build_id, "backend")
        env["TW_TEST_WINDOW_FOCUSED"] = "1"
        install_touch(work, env)
        env["TW_TEST_GESTURES"] = "3"
        logfile = work / "save/client.log"

        def log():
            return logfile.read_text(encoding="utf-8", errors="replace") if logfile.exists() else ""

        version = 3 if driver == "OpenGL" else 1
        process = executor.submit(run_client, work, [
            "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
            "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
            "gfx_vsync 0", "cl_refresh_rate 60", "cl_refresh_rate_inactive 60", "gfx_refresh_rate 60",
            "cl_show_welcome 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
            "br_indicate_finished 0", "player_name TeeWeaveSmoke", f"gfx_backend {driver}",
            f"gfx_gl_major {version}", f"gfx_gl_minor {version}", f"cl_input_fifo {pipe}",
            "cl_languagefile languages/simplified_chinese.txt",
            "tw_settings", "tw_api", "benchmark_quit 23 frames.log",
        ], env)
        with open_console(pipe) as console:
            def send(command):
                console.write((command + "\n").encode("ascii"))

            wait_for(lambda: "Exported TeeWeave/api.md" in log(), "missing API export")
            try:
                for label in "PICK START PERMISSION GRANT MINI PLUS CORNER SLIDE DEFAULT BUBBLE ON CUSTOM RETURN OFF ORIGINAL CENTER FILTER CLEAR SELF STOP".split():
                    wait_for(lambda: "TW_TOUCH_" + label in log(), "missing gesture " + label)
                    capture(work, send, log, label.lower())
                    policy = (work / "TeeWeave/policy/mods.ini").read_text()
                    if label == "START" and "grant:mod.center:" in policy:
                        raise RuntimeError("enabling the manager granted permission")
                    if label == "GRANT":
                        digest = hashlib.sha256((mods / "mod_center.luau").read_bytes()).hexdigest()
                        if f"grant:mod.center:ui.manager={digest}" not in policy:
                            raise RuntimeError("grant missing for this exact file")
                    if label in ("PLUS", "CORNER", "SLIDE", "DEFAULT"):
                        path, = (work / "TeeWeave/storage").glob("mod-mini.view-*.dat")
                        stored = dict(x.split("=", 1) for x in path.read_text().splitlines())
                        options = dict(x.split("=") for x in bytes.fromhex(stored["tw.options"]).decode().splitlines())
                        if label == "PLUS" and options["size"] != "101":
                            raise RuntimeError("step button failed")
                        if label == "CORNER" and options["corner"] != "2":
                            raise RuntimeError("choice failed")
                        if label == "SLIDE" and not 195 <= int(options["gap_x"]) <= 260:
                            raise RuntimeError("slider failed")
                        if label == "DEFAULT" and (options["size"], options["corner"], options["gap_x"]) != ("100", "1", "16"):
                            raise RuntimeError("reset failed")
                    if label in ("ON", "OFF") and f"enabled:example.bubbles={int(label == 'ON')}" not in policy:
                        raise RuntimeError("toggle failed")
                    if label == "STOP" and "enabled:mod.center=0" not in policy:
                        raise RuntimeError("manager did not disable itself")
            finally:
                send("quit")
                process.result(timeout=15)
    if any(key in log() for key in ("disabled:", "callback failed", "budget exceeded", "initialization failed")):
        raise RuntimeError("plugin error during manager journey")
    # 观察页面自己的深色底板和第二行图标，不依赖菜单背后动画的具体帧。
    for label in ("start", "mini", "custom", "return", "original", "center", "filter", "clear", "stop"):
        with Image.open(work / (label + ".png")) as shot:
            def matches(pos, target):
                return all(abs(a - b) <= 3 for a, b in zip(shot.getpixel(pos), target))
            page = matches((407, 489), (21, 34, 53))
            if page != (label in ("mini", "return", "center", "filter", "clear")):
                raise RuntimeError("unexpected page after " + label)
            if label in ("filter", "clear") and matches((81, 292), (14, 26, 42)) != (label == "filter"):
                raise RuntimeError("search results did not update")
    print("PASS", driver, "manager grant, controls, custom panel, search, native fallback, disable")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=["Vulkan", "OpenGL"], default="Vulkan")
    args = parser.parse_args()
    manager(args.build.resolve(), args.driver)
