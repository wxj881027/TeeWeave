"""在工作区内检查便携目录的首次启动和放入无清单脚本后的第二次启动。"""

import argparse
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile

from client_smoke import DRIVERS, ROOT, prepare, run_client


def verify(package, driver, collection=False):
    tmp = ROOT / "tmp"
    if tmp not in package.parents or tmp.resolve().parent != ROOT:
        raise ValueError("仅接受 tmp/ 下本次构建生成的便携目录")
    known = {"mods", "plugin-guides"} if collection else {"mods"}
    if any((package / "save").iterdir()) or set(p.name for p in (package / "TeeWeave").iterdir()) != known:
        raise ValueError("便携包包含存档、授权或额外运行数据")
    build_id = (package / "SDK/build-id.txt").read_text().strip()
    work = Path(tempfile.mkdtemp(dir=tmp, prefix="portable-")) / "便携 测试"
    print(work, flush=True)
    with socket.socket() as guard:
        guard.bind(("127.0.0.1", 0))
        env = prepare(package, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        shutil.copy2(package / "storage.cfg", work)
        shutil.copytree(package / "TeeWeave", work / "TeeWeave")
        version = 3 if driver == "OpenGL" else 1

        def ctl(*args):
            return subprocess.check_output([work / "twctl.exe", *args], cwd=work, env=env,
                                           timeout=8, encoding="utf-8", creationflags=subprocess.CREATE_NO_WINDOW)

        def launch(name, expected, *, cwd=None):
            run_client(work, [
                f"logfile {name}.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
                "cl_show_welcome 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                "br_indicate_finished 0", "player_name TeeWeaveSmoke", f"gfx_backend {driver}",
                f"gfx_gl_major {version}", f"gfx_gl_minor {version}", "tw_api", "benchmark_quit 2 frames.log",
            ], env, cwd=cwd)
            log = (work / "save" / (name + ".log")).read_text(encoding="utf-8", errors="replace")
            for marker in (f"Created {driver} ", f"TeeWeave {build_id} | {expected} mods active.", "Exported TeeWeave/api.md"):
                if marker not in log:
                    raise RuntimeError(f"{name} 缺少 {marker}")
            if "disabled:" in log or "script initialization failed" in log or "Using external backend" in log:
                raise RuntimeError("便携包出现意外加载或运行错误")
            return log

        listing = ctl("list")
        center = work / "TeeWeave/mods/mod_center.luau"
        if center.is_file():
            if center.read_bytes() != (ROOT / "teeweave/plugins/mod_center.luau").read_bytes():
                raise RuntimeError("插件中心与独立包内容不符")
            if "mod.center  luau  disabled  " not in listing:
                raise RuntimeError("插件中心必须由玩家自行开启")
        expected = 5 + int(center.is_file())
        if collection:
            scripts = list((ROOT / "teeweave/plugins/collection").glob("*/*.luau"))
            scripts.append(ROOT / "teeweave/plugins/practice_feedback.luau")
            for path in scripts:
                key = path.read_text(encoding="utf-8").splitlines()[0].removeprefix("-- id=")
                filename = path.name if key == "example.practice-feedback" else key + ".luau"
                if (work / "TeeWeave/mods" / filename).read_bytes() != path.read_bytes():
                    raise RuntimeError(f"{key} 与发行脚本不一致")
                if f"{key}  luau  disabled  " not in listing or not (work / f"TeeWeave/plugin-guides/{key}.md").is_file():
                    raise RuntimeError(f"{key} 未关闭或缺少对应指南")
            expected += len(scripts)
            if build_id not in (work / "TeeWeave/plugin-guides/index.html").read_text(encoding="utf-8"):
                raise RuntimeError("离线插件目录构建号错误")
            print("Installed", expected, "scripts and documentation")
        if listing.count("  luau  disabled  ") != expected or "DLL" in listing:
            raise RuntimeError(listing)
        # 空目录可能被解压工具跳过，保留副本以确认程序能自行创建 save。
        (work / "save").rename(work / "empty-save")
        launch("fresh", 0)
        for filename in ("api.md", "weave.d.luau"):
            if (work / "TeeWeave" / filename).read_bytes() != (package / "SDK" / filename).read_bytes():
                raise RuntimeError("便携包 API 与客户端不一致")
        (work / "TeeWeave/mods/我的脚本.luau").write_text("""
local once = true
weave.on("overlay.draw", function()
    if not once then return end
    once = false
    assert(not weave.allowed("chat.send") and not weave.allowed("game.input"))
    assert(weave.storage.write("hello", "你好") and weave.storage.read("hello") == "你好")
    weave.draw.rect(8, 8, 104, 20, 0x122235EE, 4)
    weave.draw.text(14, 12, 9, "Hello, TeeWeave!", 0x83F1D1FF)
    print("TW_PORTABLE_OK", weave.id)
end)
""", encoding="utf-8")
        for mod in ("example.bubbles", "freeze.stats", "freeze.hud"):
            ctl("enable", mod)
        if "TW_PORTABLE_OK local." not in launch("added", 4):
            raise RuntimeError("无清单脚本未执行")
        if "freeze.stats.current" not in (work / "TeeWeave/api.md").read_text(encoding="utf-8"):
            raise RuntimeError("未导出脚本提供的服务")
        # 模拟从另一个游戏目录的终端启动。该目录的配置、存档和自动执行脚本必须保持独立。
        other = work.parent / "另一个目录"
        other.mkdir()
        (other / "save").mkdir()
        (other / "data/mapres").mkdir(parents=True)
        (other / "storage.cfg").write_text("add_path save\nadd_path $DATADIR\n", encoding="ascii")
        auto = other / "save/autoexec.cfg"
        auto.write_text("echo TW_OTHER_CONFIG\n", encoding="ascii")
        foreign_log = launch("separate", 4, cwd=other)
        if "TW_OTHER_CONFIG" in foreign_log or list((other / "save").iterdir()) != [auto]:
            raise RuntimeError("读取或改写了外部工作目录中的配置")
    print(f"PASS portable {driver} {build_id}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("--driver", choices=DRIVERS, default="OpenGL")
    parser.add_argument("--collection", action="store_true", help="检查预装了玩家插件和配套指南的便携包")
    options = parser.parse_args()
    verify(options.package.resolve(), options.driver, options.collection)
