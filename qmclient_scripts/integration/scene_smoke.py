"""检查独立双连接的画中画、主画面还原及可调面板。只使用临时回环服务器。"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import socket
import tempfile
import uuid

from PIL import Image

from client_smoke import ROOT, install_backend, prepare, run_client
from settings_smoke import capture, open_console, wait_for
from world_smoke import install_advanced, local_server


def check_frame(path, visible):
    # 在游戏截图中检测上下两道边框。太阳、地形、动态粒子不能只靠整张图做相等比较。
    with Image.open(path) as shot:
        width, height = shot.size
        scale = height / 300
        left = int(width - scale * (16 + 68 * 16 / 9))
        right = int(width - scale * 16)
        pixels = shot.convert("RGB")
        x1, x2 = left + int(scale * 10), right - int(scale * 10)

        def line(y):
            return max(sum(max(pixels.getpixel((x, v))) <= 29 for x in range(x1, x2)) / (x2 - x1)
                       for v in range(int(scale * y) - 2, int(scale * y) + 3))

        found = min(line(10), line(78)) > 0.93
        if found != visible:
            raise RuntimeError(f"unexpected picture-in-picture visibility in {path.name}")
        if visible:
            # 中间应出现地图和角色的多种颜色。
            inside = {pixels.getpixel((x, y)) for x in range(x1, x2, 2)
                      for y in range(int(16 * scale), int(72 * scale), 2)}
            if len(inside) < 45:
                raise RuntimeError(f"empty scene in {path.name}")


def check_subject(path, main_in_corner):
    # 两人已走到不同位置。主身 santa_bluekitty 的红帽应当且只当控制分身时出现在窗内中心。
    # 同一帧主画面中心的红色标记应与小窗互斥，防止两边复制同一相机也能通过检查。
    with Image.open(path) as shot:
        pixels = shot.convert("RGB")
        scale = pixels.height / 300

        def has_red(x, y, radius):
            count = 0
            for px in range(int(x - radius), int(x + radius)):
                for py in range(int(y - radius), int(y + radius)):
                    r, g, b = pixels.getpixel((px, py))
                    if r > 160 and r - g > 120 and r - b > 105:
                        count += 1
            return count > 12

        center = has_red(pixels.width / 2, pixels.height / 2, 25 * scale)
        corner = has_red(pixels.width - (16 + 34 * 16 / 9) * scale, 44 * scale, 9 * scale)
        if center == corner or corner != main_in_corner:
            raise RuntimeError(f"wrong camera target in {path.name}, center={center}, corner={corner}")


def run(build, driver):
    work = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="scene-")) / driver
    print("Scene:", work, flush=True)
    pipe = "TeeWeaveScene" + uuid.uuid4().hex
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as workers:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        env["TW_TEST_SCENE"] = env["TW_TEST_WINDOW_FOCUSED"] = "1"
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        shutil.copy2(ROOT / "teeweave/examples/mini_view.luau", mods)
        shutil.copy2(Path(__file__).with_name("scene_probe.luau"), mods)
        install_backend(build, work, env, (build / "teeweave/generated/build-id.txt").read_text().strip(), "backend")
        install_advanced(build, work, env)
        logfile = work / "save/client.log"

        def log():
            return logfile.read_text(encoding="utf-8", errors="replace") if logfile.exists() else ""

        with local_server(build, work, env) as port:
            v = 3 if driver == "OpenGL" else 1
            commands = [
                "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1920", "gfx_screen_height 1080", "gfx_backgroundrender 1",
                "cl_refresh_rate 120", "cl_refresh_rate_inactive 120", "gfx_refresh_rate 120",
                "cl_show_welcome 0", "cl_motd_time 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                # 固定使用随包皮肤。关闭节日替换，避免红帽标记依赖系统日期或同时出现在两人头上。
                "events 0", "player_name Willow", "dummy_name Cedar", "player_skin santa_bluekitty", "dummy_skin default",
                "cl_languagefile languages/simplified_chinese.txt", "br_indicate_finished 0",
                "cl_showchat 0", "cl_showhud_score 0", f"gfx_backend {driver}",
                f"gfx_gl_major {v}", f"gfx_gl_minor {v}", f"connect 127.0.0.1:{port}",
                f"cl_input_fifo {pipe}", "benchmark_quit 24 frames.log",
            ]
            process = workers.submit(run_client, work, commands, env)
            with open_console(pipe) as console:
                def send(cmd):
                    console.write((cmd + "\n").encode("ascii"))

                def event(marker):
                    wait_for(lambda: marker in log(), marker, 7)

                def shot(name, visible):
                    capture(work, send, log, name)
                    check_frame(work / (name + ".png"), visible)

                try:
                    event("TW_VIEW_SOLO")
                    shot("solo", False)
                    send("dummy_connect")
                    event("TW_VIEW_DUMMY")
                    shot("dummy", True)
                    send("cl_dummy 0")
                    event("TW_VIEW_MAIN")
                    shot("main", True)
                    send("tw_enable test.advanced")
                    event("TW_WALK_END")
                    event("TW_VIEW_MAIN_FAR")
                    shot("apart", True)
                    check_subject(work / "apart.png", False)
                    send("cl_dummy 1")
                    event("TW_VIEW_DUMMY_FAR")
                    shot("switched", True)
                    check_subject(work / "switched.png", True)
                    send("dummy_disconnect")
                    event("TW_VIEW_LEFT")
                    shot("disconnected", False)
                    send("tw_options mini.view")
                    capture(work, send, log, "parameters")
                finally:
                    send("quit")
                    process.result(timeout=12)
    if f"Created {driver} " not in log() or any("teeweave:" in line and
            any(t in line for t in ("failed", "disabled:", "exceeded")) for line in log().splitlines()):
        raise RuntimeError("check scene client log")
    print("PASS", driver, "no dummy, two connections, movement, switch, disconnect")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=("Vulkan", "OpenGL"), required=True)
    args = parser.parse_args()
    run(args.build.resolve(), args.driver)
