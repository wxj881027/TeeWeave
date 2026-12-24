"""从教程原文提取脚本，走真实的保存、刷新、进图、开关与选项流程。"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re
import shutil
import socket
import tempfile
import uuid

from PIL import Image

from client_smoke import ROOT, install_backend, prepare, run_client
from settings_smoke import capture, open_console, wait_for
from world_smoke import local_server


def scripts():
    samples = {}
    for doc in (ROOT / "docs/wiki").glob("*.md"):
        for name, code in re.findall(r"<!-- sample:([\w.-]+\.luau) -->\n\x60{3}luau\n(.*?)\n\x60{3}",
                                     doc.read_text(encoding="utf-8"), re.DOTALL):
            if name in samples:
                raise ValueError(f"duplicate {name}")
            samples[name] = (code + "\n").encode("utf-8")
    return samples


def check_pixel_text(path, visible, generated=False):
    # 只读取前景文字区域。配置器测试导出的脚本使用琥珀色，左边距 68，顶边距 105。
    if generated:
        left, top, right, bottom = 74, 108, 200, 131
    else:
        left, top, right, bottom = 16, 84, 151, 106
    with Image.open(path) as image:
        pixels = image.convert("RGB")
        scale = pixels.height / 300
        count = 0
        for y in range(int(top * scale), int(bottom * scale)):
            for x in range(int(left * scale), int(right * scale)):
                r, g, b = pixels.getpixel((x, y))
                mint = g > 195 and g - r > 50 and 0 < g - b < 50
                amber = r > 230 and 186 < g < 230 and 105 < b < 145
                if (amber if generated else mint):
                    count += 1
        if (count > 30) != visible:
            raise RuntimeError(f"unexpected speed display in {path.name}, {count} foreground pixels")


def tutorial(build, driver, extra=None):
    samples = scripts()
    if extra:
        samples["my_speed.luau"] = extra.read_bytes()
    work = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="course-")) / driver
    print("Course:", work, flush=True)
    pipe = "TeeWeaveCourse" + uuid.uuid4().hex
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as workers:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        env["TW_TEST_WINDOW_FOCUSED"] = "1"
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        target = mods / "my_speed.luau"
        target.write_bytes(samples["hello.luau"])
        install_backend(build, work, env, (build / "teeweave/generated/build-id.txt").read_text().strip(), "backend")
        logfile = work / "save/client.log"

        def log():
            return logfile.read_text(encoding="utf-8", errors="replace") if logfile.exists() else ""

        with local_server(build, work, env) as port:
            version = 3 if driver == "OpenGL" else 1
            commands = [
                "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
                "cl_refresh_rate 90", "cl_refresh_rate_inactive 90", "gfx_refresh_rate 90",
                "cl_show_welcome 0", "cl_motd_time 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                "player_name Willow", "player_skin bluekitty", "cl_showchat 0", "cl_showhud_score 0",
                "cl_languagefile languages/simplified_chinese.txt", "br_indicate_finished 0",
                f"gfx_backend {driver}", f"gfx_gl_major {version}", f"gfx_gl_minor {version}",
                f"cl_input_fifo {pipe}", "benchmark_quit 24 frames.log",
            ]
            process = workers.submit(run_client, work, commands, env)
            with open_console(pipe) as console:
                def send(cmd):
                    console.write((cmd + "\n").encode("ascii"))

                def listing(*markers):
                    start = len(log())
                    def done():
                        text = log()[start:]
                        if all(marker in text for marker in markers):
                            return True
                        send("tw_list")
                        return False
                    wait_for(done, "missing " + ", ".join(markers))

                def picture(name, visible=True):
                    capture(work, send, log, name)
                    check_pixel_text(work / (name + ".png"), visible, bool(extra) and name != "velocity")

                try:
                    wait_for(lambda: "[learn.speed] 速度表已经加载" in log(), "initial hello")
                    listing("learn.speed | active")
                    capture(work, send, log, "hello")
                    target.write_bytes(samples["velocity.luau"])
                    send("tw_scan")
                    listing("learn.speed | active")
                    shutil.copy2(Path(__file__).with_name("scene_probe.luau"), mods)
                    send("tw_scan")
                    send(f"connect 127.0.0.1:{port}")
                    wait_for(lambda: "TW_VIEW_SOLO" in log(), "no character", 8)
                    picture("velocity")
                    target.write_bytes(samples["my_speed.luau"])
                    send("tw_scan")
                    listing("learn.speed | active")
                    picture("speed")
                    send("tw_disable learn.speed")
                    listing("learn.speed | disabled")
                    picture("disabled", False)
                    send("tw_enable learn.speed")
                    listing("learn.speed | active")
                    picture("enabled")
                    shutil.copy2(ROOT / "teeweave/examples/freeze_stats.luau", mods)
                    for name in ("font_demo", "preview", "motion", "motion_badge", "threshold", "notice",
                                 "my_freeze", "toggle", "second_view", "replacement"):
                        (mods / f"{name}.luau").write_bytes(samples[name + ".luau"])
                    send("tw_scan")
                    listing("learn.hud | disabled", *(f"learn.{key} | active" for key in (
                        "font", "preview", "motion", "badge", "threshold", "notice", "freeze", "toggle", "view")))
                    send("tw_enable learn.hud")
                    listing("hud = learn.hud", "learn.hud | active")
                    send("tw_disable learn.hud")
                    listing("hud = original", "learn.hud | disabled")
                    send("tw_api")
                    wait_for(lambda: "Exported TeeWeave/api.md" in log(), "no API export")
                    if "learn.motion.read" not in (work / "TeeWeave/api.md").read_text(encoding="utf-8"):
                        raise RuntimeError("no tutorial service")
                    capture(work, send, log, "shared")
                    send("tw_disable learn.motion")
                    listing("learn.badge | missing or unavailable dependency: learn.motion", "learn.speed | active")
                    send("tw_enable learn.motion")
                    listing("learn.badge | active")
                    send("tw_options learn.preview")
                    capture(work, send, log, "preview")
                    send("tw_options learn.speed")
                    capture(work, send, log, "speed-options")
                finally:
                    send("quit")
                    process.result(timeout=12)
        if f"Created {driver} " not in log() or any(
                "teeweave:" in line and any(t in line for t in ("failed", "disabled:", "exceeded"))
                for line in log().splitlines()):
            raise RuntimeError("check tutorial client log")
        print("PASS", driver, "13 tutorial scripts, live HUD, options, services and dependency recovery")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=("OpenGL", "Vulkan"), default="Vulkan")
    parser.add_argument("--generated", type=Path, help="wiki_smoke.py 下载的琥珀色速度表")
    args = parser.parse_args()
    tutorial(args.build.resolve(), args.driver, args.generated)
