"""仅使用 SDK 及原生教程中的文件编译 DLL，并在隔离客户端核对服务和脚本绑定。"""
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

from client_smoke import ROOT, prepare, run_client
from settings_smoke import open_console, wait_for


def native(build, sdk_source, driver):
    work = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="native-course-")) / driver
    print("Native course:", work, flush=True)
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as workers:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        sdk = work / "SDK"
        source = sdk / "lesson-native"
        source.mkdir(parents=True)
        shutil.copytree(sdk_source / "include", sdk / "include")
        wrapper = sdk_source / "cmake-windows.cmd" if sdk_source != ROOT / "teeweave" else ROOT / "qmclient_scripts/cmake-windows.cmd"
        shutil.copy2(wrapper, sdk)
        doc = (ROOT / "docs/wiki/native.md").read_text(encoding="utf-8")
        samples = dict(re.findall(r"<!-- sample:([\w.-]+) -->\n\x60{3}[\w+]+\n(.*?)\n\x60{3}", doc, re.DOTALL))
        for filename in ("plugin.cpp", "CMakeLists.txt", "manifest.ini"):
            (source / filename).write_text(samples[filename] + "\n", encoding="utf-8", newline="\n")

        def cmd(args, timeout=15):
            subprocess.run(args, check=True, cwd=sdk, env=env, timeout=timeout, creationflags=subprocess.CREATE_NO_WINDOW)

        cmd([sdk / "cmake-windows.cmd", "-S", "lesson-native", "-B", "out-lesson", "-G", "Ninja",
             "-DCMAKE_BUILD_TYPE=Release"], 90)
        cmd([sdk / "cmake-windows.cmd", "--build", "out-lesson", "--target", "LessonMath"], 90)
        mods = work / "TeeWeave/mods"
        package = mods / "lesson-math"
        package.mkdir(parents=True)
        dll = Path(shutil.copy2(sdk / "out-lesson/LessonMath.dll", package))
        shutil.copy2(source / "manifest.ini", package)
        (mods / "use_math.luau").write_text(samples["use_math.luau"] + "\n", encoding="utf-8")
        cmd([work / "twctl.exe", "info", "lesson.math"])
        cmd([work / "twctl.exe", "trust", "lesson.math", hashlib.sha256(dll.read_bytes()).hexdigest()])
        cmd([work / "twctl.exe", "enable", "lesson.math"])

        pipe = "TeeWeaveNativeCourse" + uuid.uuid4().hex
        version = 3 if driver == "OpenGL" else 1
        process = workers.submit(run_client, work, [
            "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
            "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
            "cl_refresh_rate 60", "cl_refresh_rate_inactive 60", "gfx_refresh_rate 60",
            "cl_show_welcome 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
            "br_indicate_finished 0", f"gfx_backend {driver}", f"gfx_gl_major {version}", f"gfx_gl_minor {version}",
            f"cl_input_fifo {pipe}", "tw_api", "benchmark_quit 12 frames.log",
        ], env)
        with open_console(pipe) as console:
            try:
                log = work / "save/client.log"
                wait_for(lambda: log.exists() and "Exported TeeWeave/api.md" in log.read_text(encoding="utf-8", errors="replace"),
                         "missing tutorial registration", 7)
                if "[lesson.consumer] LessonMath 5" not in log.read_text(encoding="utf-8", errors="replace"):
                    raise RuntimeError("did not receive expected result")
                for file in ("api.md", "weave.d.luau"):
                    if "lesson.math.length" not in (work / "TeeWeave" / file).read_text(encoding="utf-8"):
                        raise RuntimeError("missing service in " + file)
            finally:
                console.write(b"quit\n")
                process.result(timeout=14)
        cmd([work / "twctl.exe", "revoke", "lesson.math"])
        print("PASS native lesson: standalone SDK, new DLL, consumer 3/4 -> 5, API and Luau declaration")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--sdk", type=Path, default=ROOT / "teeweave")
    parser.add_argument("--driver", choices=("OpenGL", "Vulkan"), default="Vulkan")
    args = parser.parse_args()
    native(args.build.resolve(), args.sdk.resolve(), args.driver)
