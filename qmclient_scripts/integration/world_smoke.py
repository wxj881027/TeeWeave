"""在隔离目录搭建本地 DDNet 服务端与真实图形客户端，验证地图与 Mod 生命周期。"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import hashlib
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

import uuid

from client_smoke import ROOT, install_backend, prepare, run_client
from settings_smoke import capture, open_console, wait_for


def install_advanced(build, work, env):
    mods = work / "TeeWeave/mods"
    advanced = mods / "advanced"
    advanced.mkdir()
    build_id = (build / "teeweave/generated/build-id.txt").read_text().strip()
    dll = build / "teeweave/TwAdvancedFixture.dll"
    shutil.copy2(dll, advanced)
    permissions = "permissions=game.input,game.bind\n" if any(env.get(k) == "1" for k in ("TW_TEST_PARTNER", "TW_TEST_PRESSES", "TW_TEST_BRUSH")) else ""
    (advanced / "manifest.ini").write_text(
        f"id=test.advanced\nlibrary={dll.name}\nbuild={build_id}\ndefault=0\n{permissions}", encoding="ascii")
    if permissions:
        # 夹具在自己的帧回调中模拟玩家按下 +tw_action，调用链也要具备动作权限。
        for flag in ("game.input", "game.bind"):
            subprocess.run([work / "twctl.exe", "grant", "test.advanced", flag], cwd=work, env=env,
                           check=True, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
    subprocess.run([work / "twctl.exe", "trust", "test.advanced", hashlib.sha256(dll.read_bytes()).hexdigest()],
                   cwd=work, env=env, check=True, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)


def play(work, command, env):
    pipe = "TeeWeavePlay" + uuid.uuid4().hex

    def log():
        path = work / "save/client.log"
        return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""

    with ThreadPoolExecutor(max_workers=1) as executor:
        process = executor.submit(run_client, work, [*command, f"cl_input_fifo {pipe}",
                                  "dummy_name Mini", "benchmark_quit 16 frames.log"], env)
        with open_console(pipe) as console:
            def send(cmd):
                console.write((cmd + "\n").encode("ascii"))

            def event(text, timeout=4):
                wait_for(lambda: text in log(), text, timeout)

            event("TW_SMOKE_HUD", 6)
            send("dummy_connect")
            event("TW_ACTION_DUMMY", 6)
            event("TW_ACTION_SENT")
            event("TW_ACTION_MESSAGE")
            event("TW_ACTION_POSITION")
            send("+tw_action sample")
            event("TW_ACTION_BINDING")
            send("cl_dummy 0")
            event("TW_ACTION_SWITCH")
            capture(work, send, log, "game")
            send("tw_enable tw.replacements")
            event("TW_REPLACE_HUD")
            send("tw_list")
            event("scoreboard = tw.replacements")
            send("tw_enable test.advanced")
            event("TW_BOARD_PRESS")
            event("TW_REPLACE_SCORES")
            capture(work, send, log, "scoreboard")
            event("TW_BOARD_RELEASE")
            send("tw_disable tw.replacements")
            wait_for(lambda: "enabled:tw.replacements=0" in (work / "TeeWeave/policy/mods.ini").read_text(), "disable")
            def disabled():
                if "tw.replacements | disabled" in log():
                    return True
                send("tw_list")
                return False

            wait_for(disabled, "replacements still active")
            if "TW_TILES_LOAD" in log():
                send("tw_disable tw.tiles")
                event("TW_TILES_UNLOAD")
                send("tw_list")
                event("map = original")
                capture(work, send, log, "original")
            # 客户端使用非阻塞管道。等它处理完最后一条命令再关闭写入端。
            send("quit")
            process.result(timeout=15)


@contextmanager
def local_server(build, work, env):
    server = work / "server"
    server.mkdir()
    shutil.copy2(build / "DDNet-Server.exe", server)
    for dll in build.glob("*.dll"):
        shutil.copy2(dll, server)
    (server / "save").mkdir()
    (server / "storage.cfg").write_text("add_path save\nadd_path ../data\n", encoding="ascii")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        udp.bind(("127.0.0.1", 0))
        port = udp.getsockname()[1]
    with (server / "output.log").open("wb") as output:
        proc = subprocess.Popen([server / "DDNet-Server.exe", "-s", "bindaddr 127.0.0.1",
                                 "sv_ipv4only 1", f"sv_port {port}", "sv_port_file port.txt",
                                 "sv_map Sunny Side Up", "sv_register 0", "sv_name TeeWeaveLocal",
                                 "logfile server.log", "sv_dnsbl 0", "sv_spamprotection 0"],
                                cwd=server, env=env, creationflags=subprocess.CREATE_NO_WINDOW,
                                stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 12
            while not (server / "save/port.txt").exists():
                if proc.poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError("local server failed to start")
                time.sleep(0.04)
            if int((server / "save/port.txt").read_text()) != port:
                raise RuntimeError("unexpected local server address")
            yield port
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)


def install_tiles(build, work, env, immediate=False):
    folder = work / "TeeWeave/mods/tiles"
    folder.mkdir()
    source = build / "teeweave/map-example"
    dll = build / "teeweave/TwImmediateTiles.dll" if immediate else source / "tw_map_example.dll"
    if ROOT not in dll.resolve().parents:
        raise ValueError("示例 DLL 必须由工作区构建")
    shutil.copy2(dll, folder / "tw_map_example.dll")
    shutil.copy2(source / "manifest.ini", folder)
    digest = hashlib.sha256(dll.read_bytes()).hexdigest()
    subprocess.run([work / "twctl.exe", "trust", "tw.tiles", digest], cwd=work, env=env,
                   check=True, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)


def run(build, root, driver, renderer, examples, interactive):
    work = root / (driver + ("-tiles" if renderer else "-vanilla"))
    print("Working directory:", work, flush=True)
    with socket.socket() as guard:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        shutil.copy2(Path(__file__).with_name("tw_smoke.luau"), mods)
        for name in examples:
            shutil.copy2(ROOT / "teeweave/examples" / name, mods)
        if interactive:
            env["TW_TEST_WINDOW_FOCUSED"] = "1"
            install_backend(build, work, env, (build / "teeweave/generated/build-id.txt").read_text().strip(), "backend")
            install_advanced(build, work, env)
            for filename in ["world_actions.luau", "world_replace.luau"]:
                shutil.copy2(Path(__file__).with_name(filename), mods)
            for permission in ["game.weapon", "chat.send", "game.input", "config.overlay"]:
                subprocess.run([work / "twctl.exe", "grant", "tw.actions", permission], cwd=work, env=env,
                               check=True, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        if renderer:
            install_tiles(build, work, env)
        with local_server(build, work, env) as port:
            v = 3 if driver == "OpenGL" else 1
            command = [
                "tw_api", "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
                "cl_refresh_rate 120", "cl_refresh_rate_inactive 120", "gfx_refresh_rate 120",
                "cl_show_welcome 0", "cl_motd_time 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                "player_name TeeWeaveSmoke", "br_indicate_finished 0", f"gfx_backend {driver}",
                f"gfx_gl_major {v}", f"gfx_gl_minor {v}", f"connect 127.0.0.1:{port}",
            ]
            if interactive:
                play(work, command, env)
            else:
                run_client(work, [*command, "benchmark_quit 6 frames.log"], env)
    log = (work / "save/client.log").read_text(encoding="utf-8", errors="replace")
    expected = ["TW_SMOKE_" + event for event in ("INIT", "OVERLAY", "MAP", "WORLD", "HUD", "TICK", "RESET")]
    expected.append("Exported TeeWeave/api.md")
    count = 1 + len(examples) + int(renderer) + int(interactive)
    expected.append(f"| {count} mods active.")
    if renderer:
        expected.extend("TW_TILES_" + event for event in ("LOAD", "BACKGROUND", "FOREGROUND", "CACHE_HIT", "UNLOAD"))
    if interactive:
        expected.extend(["TW_BACKEND_PROBE", "TW_ACTION_DUMMY", "TW_ACTION_MESSAGE", "TW_REPLACE_HUD", "TW_REPLACE_SCORES"])
        if log.count("TW_SMOKE_MAP") != 1 or (renderer and log.count("TW_TILES_LOAD") != 1):
            raise RuntimeError("unrelated toggle reinitialized the map")
    missing = [marker for marker in expected if marker not in log]
    if f"Created {driver} " not in log:
        missing.append(driver)
    for line in log.splitlines():
        if "teeweave:" in line.lower() and any(x in line for x in ("disabled:", "failed", "assertion", "exceeded")):
            raise RuntimeError(line)
    if missing:
        raise RuntimeError(f"missing events: {missing}")
    print(driver, "map override" if renderer else "stock map", "passed", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=["OpenGL", "Vulkan"], default="OpenGL")
    parser.add_argument("--renderer", action="store_true")
    parser.add_argument("--examples", action="store_true")
    parser.add_argument("--play", action="store_true", help="验证分身、聊天、指令、HUD、计分板与游戏截图")
    args = parser.parse_args()
    build_path = args.build.resolve()
    if ROOT not in build_path.parents:
        raise ValueError("expected workspace build")
    (ROOT / "tmp").mkdir(exist_ok=True)
    work_path = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="world-"))
    files = ["comet.luau", "bubbles.luau", "freeze_stats.luau", "freeze_hud.luau", "mini_view.luau"] if args.examples else []
    run(build_path, work_path, args.driver, args.renderer, files, args.play)
