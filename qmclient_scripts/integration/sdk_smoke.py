"""在临时客户端中用独立 SDK 原样验证原生服务、Luau 消费者及授权撤销。"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile
import uuid

from client_smoke import DRIVERS, ROOT, prepare, run_client
from settings_smoke import open_console, wait_for
from world_smoke import local_server


def verify(package, sdk, counter, build, driver):
    tmp = ROOT / "tmp"
    if tmp.resolve().parent != ROOT or any(tmp not in path.parents for path in (package, sdk, counter)):
        raise ValueError("请使用 tmp/ 中解压的本地包和独立编译的示例")
    if ROOT not in build.parents:
        raise ValueError("测试服务端必须来自工作区")
    dll = counter / "TwCounter.dll"
    if tmp not in dll.resolve().parents:
        raise ValueError("计数器 DLL 必须来自测试目录")
    work = Path(tempfile.mkdtemp(dir=tmp, prefix="sdk-service-")) / driver
    print(work, flush=True)
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as executor:
        guard.bind(("127.0.0.1", 0))
        env = prepare(package, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        mods = work / "TeeWeave/mods"
        (mods / "counter").mkdir(parents=True)
        for name in ("TwCounter.dll", "manifest.ini"):
            shutil.copy2(counter / name, mods / "counter")
        shutil.copy2(sdk / "native-example/use_counter.luau", mods)
        pipe = "TeeWeaveSdk" + uuid.uuid4().hex
        logfile = work / "save/client.log"
        digest = hashlib.sha256(dll.read_bytes()).hexdigest()

        def log():
            return logfile.read_text(encoding="utf-8", errors="replace") if logfile.exists() else ""

        def change_trust(command):
            subprocess.run([work / "twctl.exe", command, "counter", digest], cwd=work, env=env,
                           check=True, timeout=5, creationflags=subprocess.CREATE_NO_WINDOW,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

        version = 3 if driver == "OpenGL" else 1
        with local_server(build, work, env) as port:
            process = executor.submit(run_client, work, [
                "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
                "gfx_vsync 0", "cl_refresh_rate 60", "cl_refresh_rate_inactive 60",
                "cl_show_welcome 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                "br_indicate_finished 0", "player_name TeeWeaveSDK", f"gfx_backend {driver}",
                f"gfx_gl_major {version}", f"gfx_gl_minor {version}", f"cl_input_fifo {pipe}",
                "tw_api", "benchmark_quit 18 frames.log",
            ], env)
            with open_console(pipe) as console:
                def send(command):
                    console.write((command + "\n").encode("ascii"))

                def check_export(present):
                    docs = (work / "TeeWeave/api.md").read_text(encoding="utf-8")
                    types = (work / "TeeWeave/weave.d.luau").read_text(encoding="utf-8")
                    for name in ("counter.open", "counter.add", "counter.changed", "counter.close", "counter.value"):
                        if (name in docs) != present or (name in types) != present:
                            raise RuntimeError("unexpected SDK declaration " + name)

                def refresh(text):
                    start = len(log())
                    send("tw_scan")

                    def status():
                        if text in log()[start:]:
                            return True
                        send("tw_list")
                        return False

                    wait_for(status, text)
                    send("tw_api")
                    wait_for(lambda: "Exported TeeWeave/api.md" in log()[start:], "missing export")

                wait_for(lambda: "Exported TeeWeave/api.md" in log(), "initial registry export")
                if "native library requires explicit trust" not in log() or f"Created {driver} " not in log():
                    raise RuntimeError("missing trust check or unexpected driver")
                check_export(False)
                change_trust("trust")
                refresh("counter.client | active")
                check_export(True)
                shutil.copy2(work / "TeeWeave/weave.d.luau", work / "counter.d.luau")
                send(f"connect 127.0.0.1:{port}")
                wait_for(lambda: "'TeeWeaveSDK' entered and joined" in log(), "could not join", 8)
                start = len(log())
                send("disconnect")
                wait_for(lambda: "[counter.client] Counter " in log()[start:], "no counter event after disconnect")
                change_trust("revoke")
                refresh("counter.client | missing or unavailable dependency: counter")
                check_export(False)
                send("quit")
                process.result(timeout=12)
        counts = [int(n) for n in re.findall(r"\[counter\.client\] Counter (\d+)", log())]
        if not counts or counts != list(range(42, 42 + len(counts) * 2, 2)) or "callback failed" in log():
            raise RuntimeError(f"unexpected counter lifetime {counts}")
        subprocess.run([build / "teeweave/tw_api_tests.exe", work / "counter.d.luau"], cwd=work, env=env,
                       timeout=8, check=True, creationflags=subprocess.CREATE_NO_WINDOW)
        print("PASS SDK service", driver, counts, "revoked and removed exported bindings")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("sdk", type=Path)
    parser.add_argument("counter", type=Path, help="独立编译的计数器示例输出目录")
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=DRIVERS, default="Vulkan")
    args = parser.parse_args()
    verify(args.package.resolve(), args.sdk.resolve(), args.counter.resolve(), args.build.resolve(), args.driver)
