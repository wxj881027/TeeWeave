"""用工作区客户端自己的本地控制台检查设置、重载和类型导出。"""
import argparse
import hashlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time
import uuid

from client_smoke import ROOT, install_backend, prepare, run_client


def wait_for(condition, description, timeout=5):
    end = time.monotonic() + timeout
    while not condition():
        if time.monotonic() >= end:
            raise TimeoutError(description)
        time.sleep(0.025)


def open_console(name, timeout=22):
    end = time.monotonic() + timeout
    while True:
        try:
            return open("\\\\.\\pipe\\" + name, "r+b", buffering=0)
        except (FileNotFoundError, PermissionError):
            if time.monotonic() >= end:
                raise TimeoutError("client console did not start")
            time.sleep(0.05)


def capture(work, send, log, name):
    before = log().count("Saved screenshot to")
    send("screenshot")
    wait_for(lambda: log().count("Saved screenshot to") > before, "missing screenshot " + name)
    image = max((work / "save/screenshots").glob("*.png"), key=lambda item: item.stat().st_mtime_ns)
    wait_for(lambda: image.read_bytes().endswith(b"IEND\xaeB\x60\x82"), "incomplete PNG")
    shutil.copy2(image, work / (name + ".png"))


def install_touch(work, env):
    dll = ROOT / "tmp/tw-touch/TwTouchFixture.dll"
    folder = work / "TeeWeave/mods/touch"
    folder.mkdir()
    shutil.copy2(dll, folder)
    (folder / "manifest.ini").write_text(f"id=test.touch\nlibrary={dll.name}\n", encoding="ascii")
    subprocess.run([work / "twctl.exe", "trust", "test.touch", hashlib.sha256(dll.read_bytes()).hexdigest()],
                   cwd=work, env=env, check=True, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
    env["TW_TEST_GESTURES"] = "1"


class Gestures:
    """只操作测试 DLL 所在的客户端。等待上一个动作的帧确认后再继续。"""

    def __init__(self, work, send, log, width=1280, height=720):
        self.work, self.send, self.log = work, send, log
        self.width, self.height = width, height
        self.count = 0

    def capture(self, name):
        capture(self.work, self.send, self.log, name)

    def __call__(self, name, x=0, y=0, *, text="", end=0, key="", repeat=False, wheel=0):
        self.count += 1
        mode = "hold" if repeat else "key" if key else "text" if text else "drag" if end else "wheel" if wheel else "tap"
        packet = f"{self.count} {mode} {x/self.width} {wheel or y/self.height} {end/self.width} {key or text}\n"
        step = self.work / "tw-touch.step"
        temp = self.work / "tw-touch.tmp"
        temp.write_text(packet, encoding="utf-8")
        def publish():
            try:
                temp.replace(step)
                return True
            except PermissionError:
                return False
        wait_for(publish, "test gesture file busy")
        wait_for(lambda: f"TW_TOUCH_DONE {self.count}." in self.log(), f"missing gesture {self.count} {name}")
        if name:
            self.capture(name)

    def policy(self):
        return (self.work / "TeeWeave/policy/mods.ini").read_text(encoding="utf-8")

    def storage(self, mod, digest="*"):
        matches = list((self.work / "TeeWeave/storage").glob(f"mod-{mod}-{digest}.dat"))
        if len(matches) != 1:
            raise RuntimeError(f"expected one settings file for {mod}, found {len(matches)}")
        return {k: bytes.fromhex(v).decode() for k, v in
                (line.split("=", 1) for line in matches[0].read_text().splitlines())}

    def options(self, mod, digest="*"):
        return dict(row.split("=", 1) for row in self.storage(mod, digest)["tw.options"].splitlines())


def verify_touch(work, send, log):
    g = Gestures(work, send, log)
    g("permission", 1020, 158)
    if "demo.camera" in g.policy() or "TW_INPUT_" in log():
        raise RuntimeError("opening consent must not start a disabled script")
    g("cancelled", 659, 567)
    if "demo.camera" in g.policy() or "TW_INPUT_" in log():
        raise RuntimeError("cancelled prompt changed state")
    # 两项可选权限均保持关闭，启动不需要额外能力的部分。
    g("", 1022, 158)
    g("enabled", 838, 566)
    if "TW_INPUT_DENIED" not in log() or "TW_INPUT_ALLOWED" in log() or "grant:demo.camera" in g.policy():
        raise RuntimeError("optional permission was granted implicitly")
    g("", 748, 245)
    g("access", 974, 300)
    g("", 880, 289)
    g("granted", 832, 564)
    digest = hashlib.sha256((work / "TeeWeave/mods/camera.luau").read_bytes()).hexdigest()
    if f"grant:demo.camera:game.input={digest}" not in g.policy() or "TW_INPUT_ALLOWED" not in log():
        raise RuntimeError("button did not grant input to the selected script")
    g("", 982, 298)
    g("", 876, 291)
    g("revoked", 828, 565)
    if "grant:demo.camera" in g.policy() or log().count("TW_INPUT_DENIED") != 2:
        raise RuntimeError("revocation did not restart the script without permission")
    g("bubbles", 180, 322)
    g("", 1014, 157)
    g("options", 994, 381)
    g("short", 326, 338)
    if g.storage("example.bubbles").get("duration") != "2":
        raise RuntimeError("bubble option was not saved as 2 seconds")
    g("", 1017, 81)
    g("disabled", 1010, 155)
    if "enabled:example.bubbles=0" not in g.policy() or "callback failed" in log():
        raise RuntimeError("could not disable bubbles after returning")


def verify_parameters(work, send, log):
    g = Gestures(work, send, log)

    def check(label, x, y, key, expected, end=0):
        g(label, x, y, end=end)
        values = g.options("mini.view")
        if not expected(int(values[key])):
            raise RuntimeError(f"{label} failed, got {values}")
        return values

    check("larger", 1047, 422, "size", lambda x: x == 101)
    check("dock", 1047, 513, "corner", lambda x: x == 2)
    check("margin", 755, 556, "gap_x", lambda x: 150 <= x <= 265, 905)
    final = check("reset", 995, 378, "gap_x", lambda x: x == 16)
    if final["size"] != "100" or final["corner"] != "1" or "callback failed" in log():
        raise RuntimeError("parameter reset did not restore all changed values")


def settings(build, driver, english=False, touch=False, parameters=False):
    root = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="settings-"))
    work = root / driver
    print("Settings:", work, flush=True)
    pipe = "TeeWeaveTest" + uuid.uuid4().hex
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as executor:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        for src in (ROOT / "teeweave/examples").glob("*.luau"):
            enabled = int(parameters and src.name == "mini_view.luau")
            (mods / src.name).write_bytes(f"-- default={enabled}\n".encode() + src.read_bytes())
        (mods / "camera.luau").write_text(
            "-- id=demo.camera\n-- name=Camera controls\n-- permissions=game.input,game.weapon\n-- default=0\n",
            encoding="utf-8")
        build_id = (build / "teeweave/generated/build-id.txt").read_text().strip()
        install_backend(build, work, env, build_id, "backend")
        env["TW_TEST_WINDOW_FOCUSED"] = "1"
        if touch:
            with (mods / "camera.luau").open("a", encoding="utf-8") as camera:
                camera.write('assert(not weave.allowed("game.weapon"))\n')
                camera.write('print(if weave.allowed("game.input") then "TW_INPUT_ALLOWED" else "TW_INPUT_DENIED")\n')
            install_touch(work, env)
        if parameters:
            install_touch(work, env)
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
            *([] if english else ["cl_languagefile languages/simplified_chinese.txt"]),
            "tw_options mini.view" if parameters else "tw_settings", "tw_api", "benchmark_quit 23 frames.log",
        ], env)
        with open_console(pipe) as console:
            def send(command):
                console.write((command + "\n").encode("ascii"))

            wait_for(lambda: "Exported TeeWeave/api.md" in log(), "missing API export")
            api = (work / "TeeWeave/api.md").read_text(encoding="utf-8")
            types = (work / "TeeWeave/weave.d.luau").read_text(encoding="utf-8")
            if "game.map_ready" not in api or "storage.write" not in types or "freeze.stats.current" in types:
                raise RuntimeError("unexpected builtin registry")
            if parameters:
                try:
                    verify_parameters(work, send, log)
                finally:
                    send("quit")
                    process.result(timeout=15)
                print("PASS options", driver, "button, choice, slider drag, saved values and reset")
                return
            if touch:
                try:
                    verify_touch(work, send, log)
                finally:
                    send("quit")
                    process.result(timeout=15)
                print("PASS touch", driver, "enabled, cancelled, granted, revoked, saved options and disabled")
                return

            send("tw_enable freeze.hud")
            send("tw_enable example.bubbles")
            wait_for(lambda: "missing or unavailable dependency: freeze.stats" in log(), "missing dependency diagnostic")
            send("tw_enable freeze.stats")
            wait_for(lambda: "enabled:freeze.stats=1" in (work / "TeeWeave/policy/mods.ini").read_text(),
                     "missing policy update")
            def has_status(text):
                if text in log():
                    return True
                send("tw_list")
                return False

            wait_for(lambda: has_status("freeze.hud | active"), "dependent failed to resume")
            capture(work, send, log, "settings")
            send("tw_options example.bubbles")
            capture(work, send, log, "options")
            send("tw_settings")
            # 验证正在运行的目录可发现新增、改写和移出的单文件 Mod。
            extra = mods / "fresh.luau"
            extra.write_text('print("TW_ADDED")', encoding="utf-8")
            send("tw_scan")
            wait_for(lambda: "TW_ADDED" in log(), "addition not detected")
            extra.write_text('print("TW_CHANGED")', encoding="utf-8")
            send("tw_scan")
            wait_for(lambda: "TW_CHANGED" in log(), "change not detected")
            extra.rename(work / "fresh.luau")
            send("tw_scan")
            send("tw_disable freeze.stats")
            wait_for(lambda: log().count("missing or unavailable dependency: freeze.stats") >= 2, "missing dependency after disable")
            wait_for(lambda: has_status("freeze.stats | disabled"), "did not disable provider")
            send("tw_reload")
            wait_for(lambda: "1 mods active." in log(), "full reload did not restore previous selection")
            # 客户端使用非阻塞管道。等它处理完最后一条命令再关闭写入端。
            send("quit")
            process.result(timeout=15)
    if log().count("TW_ADDED") != 1 or log().count("TW_CHANGED") != 1:
        raise RuntimeError("unchanged script ran again or removed script remained")
    if "example.bubbles | active" not in log() or "0 mods active." not in log():
        raise RuntimeError("unexpected state")
    if (work / "options.png").read_bytes() == (work / "settings.png").read_bytes():
        raise RuntimeError("options did not change the screen")
    if "disabled:" in log() or "callback failed" in log():
        raise RuntimeError("mod failed in settings")
    print("PASS settings", driver, "captured management and options")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=["OpenGL", "Vulkan"], default="OpenGL")
    parser.add_argument("--english", action="store_true")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--touch", action="store_true")
    mode.add_argument("--parameters", action="store_true")
    args = parser.parse_args()
    (ROOT / "tmp").mkdir(exist_ok=True)
    settings(args.build.resolve(), args.driver, args.english, args.touch, args.parameters)
