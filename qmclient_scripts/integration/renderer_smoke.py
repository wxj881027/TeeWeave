"""同局验证地图替换竞争、显式选择、渲染失败回退和无关 HUD 的生命周期。"""

import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import socket
import subprocess
import tempfile
import uuid

from client_smoke import DRIVERS, ROOT, install_backend, prepare, run_client
from settings_smoke import capture, open_console, wait_for
from world_smoke import install_tiles, local_server


def install_scripts(mods):
    (mods / "fault.luau").write_text("""-- id=test.fault
-- replaces=map
weave.on("map.load", function()
    print("TW_FAULT_LOAD")
    return true
end)
weave.on("map.background", function()
    error("TW_RENDER_EXPECTED_ERROR")
end)
weave.on("map.foreground", function() return true end)
weave.on("map.unload", function() end)
""", encoding="utf-8")
    (mods / "witness.luau").write_text("""-- id=test.hud
local frames = 0
print("TW_WITNESS_STARTED")
weave.on("hud.draw", function()
    frames += 1
    if frames % 20 == 1 then print("TW_WITNESS_DRAW", frames) end
    weave.draw.rect(10, 60, 60, 16, 0x162840FF, 4)
    weave.draw.text(15, 63, 9, "HUD " .. frames, 0x87EAD8FF)
end)
""", encoding="utf-8")


def play(work, console, env):
    path = work / "save/client.log"

    def log():
        return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""

    def send(command):
        console.write((command + "\n").encode("ascii"))

    def select(target, marker):
        subprocess.run([work / "twctl.exe", "select", "map", target], cwd=work, env=env,
                       check=True, timeout=5, creationflags=subprocess.CREATE_NO_WINDOW, stdout=subprocess.PIPE)
        start = len(log())
        send("tw_scan")
        wait_for(lambda: marker in log()[start:], "did not observe " + marker)

    wait_for(lambda: "TW_WITNESS_DRAW" in log(), "missing initial HUD", 8)
    send("tw_list")
    wait_for(lambda: "map = original" in log(), "two candidates must keep original map")
    if "TW_TILES_LOAD" in log() or "TW_FAULT_LOAD" in log():
        raise RuntimeError("renderer loaded without player choice")
    capture(work, send, log, "conflict")
    select("tw.tiles", "TW_TILES_CACHE_HIT")
    capture(work, send, log, "tiles")
    select("test.fault", "TW_RENDER_EXPECTED_ERROR")
    start = len(log())
    wait_for(lambda: "TW_WITNESS_DRAW" in log()[start:], "unrelated HUD stopped on failure")
    capture(work, send, log, "recovered")
    select("tw.tiles", "TW_TILES_FOREGROUND")
    capture(work, send, log, "again")
    if log().count("TW_WITNESS_STARTED") != 1 or log().count("TW_FAULT_LOAD") != 1:
        raise RuntimeError("unrelated mod restarted or failing mod was retried")
    if log().count("TW_TILES_LOAD") != 2 or log().count("TW_TILES_UNLOAD") != 1:
        raise RuntimeError("unexpected renderer ownership changes")
    send("quit")


def verify(build, driver):
    work = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="renderer-")) / driver
    print(work, flush=True)
    pipe = "TeeWeaveSlots" + uuid.uuid4().hex
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as executor:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        env["TW_TEST_WINDOW_FOCUSED"] = "1"
        install_backend(build, work, env, (build / "teeweave/generated/build-id.txt").read_text().strip(), "backend")
        install_tiles(build, work, env)
        install_scripts(work / "TeeWeave/mods")
        version = 3 if driver == "OpenGL" else 1
        with local_server(build, work, env) as port:
            process = executor.submit(run_client, work, [
                "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
                "gfx_vsync 0", "cl_refresh_rate 60", "cl_refresh_rate_inactive 60",
                "cl_show_welcome 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                "br_indicate_finished 0", "player_name TeeWeaveSlots", f"gfx_backend {driver}",
                f"gfx_gl_major {version}", f"gfx_gl_minor {version}", f"cl_input_fifo {pipe}",
                f"connect 127.0.0.1:{port}", "benchmark_quit 18 frames.log",
            ], env)
            with open_console(pipe) as console:
                play(work, console, env)
                process.result(timeout=12)
    log = (work / "save/client.log").read_text(encoding="utf-8", errors="replace")
    if f"Created {driver} " not in log or log.count("TW_TILES_UNLOAD") != 2:
        raise RuntimeError("unexpected backend or final map unload")
    print("PASS", driver, "conflict, selection, scripted draw failure, live HUD and renderer reselection")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=DRIVERS, default="Vulkan")
    args = parser.parse_args()
    (ROOT / "tmp").mkdir(exist_ok=True)
    verify(args.build.resolve(), args.driver)
