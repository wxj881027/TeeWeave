"""在隔离工作区验证插件搜索、授权、输入和升级。"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import hashlib
from pathlib import Path
import shutil
import socket
import tempfile
import uuid

from PIL import Image

from client_smoke import ROOT, install_backend, prepare, run_client
from settings_smoke import Gestures, install_touch, open_console, wait_for


@contextmanager
def browser(build, driver, setup, width=1280, height=720, english=False, work=None, timeout=60):
    if not work:
        work = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="browser-")) / driver
    print("Browser:", work, flush=True)
    pipe = "TeeWeaveTest" + uuid.uuid4().hex
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as executor:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        setup(mods)
        build_id = (build / "teeweave/generated/build-id.txt").read_text().strip()
        install_backend(build, work, env, build_id, "backend")
        env["TW_TEST_WINDOW_FOCUSED"] = "1"
        install_touch(work, env)
        logfile = work / "save/client.log"

        def log():
            return logfile.read_text(encoding="utf-8", errors="replace") if logfile.exists() else ""

        version = 3 if driver == "OpenGL" else 1
        process = executor.submit(run_client, work, [
            "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
            f"gfx_screen_width {width}", f"gfx_screen_height {height}", "gfx_backgroundrender 1",
            "gfx_vsync 0", "cl_refresh_rate 60", "cl_refresh_rate_inactive 60", "gfx_refresh_rate 60",
            "cl_show_welcome 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
            "br_indicate_finished 0", "player_name TeeWeaveSmoke", f"gfx_backend {driver}",
            f"gfx_gl_major {version}", f"gfx_gl_minor {version}", f"cl_input_fifo {pipe}",
            *([] if english else ["cl_languagefile languages/simplified_chinese.txt"]),
            "tw_settings", "tw_api", f"benchmark_quit {timeout - 4} frames.log",
        ], env, timeout=timeout)
        with open_console(pipe, timeout=35) as console:
            def send(command):
                console.write((command + "\n").encode("utf-8"))

            try:
                wait_for(lambda: "Exported TeeWeave/api.md" in log(), "missing API export")
                gestures = Gestures(work, send, log, width, height)
                gestures.env = env
                yield gestures
            finally:
                if not process.done():
                    send("quit")
                process.result(timeout=15)
    if any(key in log() for key in ("callback failed", "budget exceeded", "initialization failed")):
        raise RuntimeError("plugin failure during browser journey")


def collection(mods):
    for source in (ROOT / "teeweave/plugins/collection").rglob("*.luau"):
        shutil.copy2(source, mods / (source.parent.name + "-" + source.name))
    for source in (ROOT / "teeweave/examples").glob("*.luau"):
        (mods / source.name).write_bytes(b"-- default=0\n" + source.read_bytes())
    shutil.copy2(ROOT / "teeweave/plugins/mod_center.luau", mods)


def verify_browser(build, driver):
    with browser(build, driver, collection, timeout=75) as g:
        files = g.work / "TeeWeave/mods"
        expected = hashlib.sha256((files / "Qm-repeat.luau").read_bytes()).hexdigest()
        g.capture("library")
        g("found", 158, 80, text="复读")
        g("consent", 1023, 153)
        if "qm.repeat" in g.policy():
            raise RuntimeError("opening a dialog changed the policy")
        g("cancelled", 672, 565)
        if "qm.repeat" in g.policy():
            raise RuntimeError("cancel enabled a mod or granted access")
        # 使用另一种分隔符也能通过原配置名搜索到同一个插件。
        g("", 719, 83)
        g("alias", 177, 84, text="QM-REPEAT")
        g("", 1024, 161)
        g("needs-key", 830, 567)
        for perm in ("game.bind", "chat.send"):
            if f"grant:qm.repeat:{perm}={expected}" not in g.policy() or "enabled:qm.repeat=1" not in g.policy():
                raise RuntimeError("the required grants and enable request must be saved together")
        g("", 950, 428)
        g("conflict", key="A")
        g("", 1037, 429)
        if list((g.work / "TeeWeave/storage").glob("mod-qm.repeat-*.dat")):
            raise RuntimeError("cancelled key conflict persisted")
        g("", 958, 427)
        g("bound", key="F8")
        if not g.storage("qm.repeat")["tw.bindings"].startswith("qm.repeat "):
            raise RuntimeError("selected shortcut not stored for the action")
        g("", 1055, 510)
        g("adjusted", 874, 602)
        if g.options("qm.repeat") != {"window": "1001", "timeout": "20", "own": "1"}:
            raise RuntimeError("edited the wrong option")
        g("", 755, 249)
        g("access", 989, 295)
        g("", 870, 379)
        g("revoked", 841, 564)
        if "grant:qm.repeat:chat.send" in g.policy() or "grant:qm.repeat:game.bind" not in g.policy():
            raise RuntimeError("revoking one grant affected a different grant")
        g.send("tw_enable qm.repeat")
        g("again", key="Return")
        if "grant:qm.repeat:chat.send" in g.policy():
            raise RuntimeError("Return must not approve a prompt")
        g("restored", 839, 567)
        if "grant:qm.repeat:chat.send" not in g.policy():
            raise RuntimeError("tw_enable did not open consent")
        g("", 718, 82)
        g("", 172, 84, text="qm.practice")
        g("practice-review", 1025, 160)
        g("", 874, 425)
        g("practice", 866, 618)
        for name in ("game.bind", "game.practice", "camera.control"):
            if f"grant:qm.practice:{name}=" not in g.policy():
                raise RuntimeError("missing selected permission " + name)
        if "grant:qm.practice:render.style" in g.policy():
            raise RuntimeError("unselected access was granted")
        g("", 716, 84)
        g("", 139, 83, text="qm.follow")
        g("", 1019, 156)
        g("follow", 853, 512)
        # 用可见输入框定位首行。说明文字增加一行时，控件会随文案下移。
        with Image.open(g.work / "follow.png") as screen:
            first = next((y for y in range(339, 550)
                          if all(min(screen.getpixel((964, dy))[:3]) > 95 for dy in range(y, y + 15))), None)
        if first is None:
            raise RuntimeError("follow input was not visible")
        center = first + 12
        g("typed", 719, center, text="TwDemo83")
        if "[qm.follow] 已选择目标" in g.log():
            raise RuntimeError("typing started the action before applying")
        g("following", 1032, center)
        wait_for(lambda: "[qm.follow] 已选择目标" in g.log(), "text field did not submit target")
        g("stop", 1031, center)
        wait_for(lambda: "[qm.follow] 已停止跨服跟随" in g.log(), "failed to stop following")
        g("tools", 1043, 80)
        g("metrics", 873, 154)
        g("", 996, 153)
        if g.log().count("Exported TeeWeave/api.md") < 2:
            raise RuntimeError("Tools failed to export API docs")
    print("PASS", driver, "library, keyword search, permission lifecycle, key conflict, settings, follow controls, tools")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=["Vulkan", "OpenGL"], default="Vulkan")
    args = parser.parse_args()
    verify_browser(args.build.resolve(), args.driver)
