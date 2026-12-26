"""用隔离开发实例检查替换管理页、权限弹窗、参数、搜索和退回内置页。"""
import argparse
import hashlib
from pathlib import Path
import shutil

from PIL import Image

from browser_smoke import ROOT, browser


def examples(mods):
    for src in (ROOT / "teeweave/examples").glob("*.luau"):
        enabled = int(src.name in ("mini_view.luau", "comet.luau"))
        (mods / src.name).write_bytes(f"-- default={enabled}\n".encode() + src.read_bytes())
    shutil.copy2(ROOT / "teeweave/plugins/mod_center.luau", mods)
    shutil.copy2(ROOT / "teeweave/plugins/collection/Qm/repeat.luau", mods)


def manager(build, driver):
    with browser(build, driver, examples) as g:
        work = g.work
        print("Manager:", work, flush=True)
        g("pick", 118, 80, text="mod.center")
        g("start", 1013, 161)
        if "mod.center" in g.policy():
            raise RuntimeError("opening consent must not enable the manager")
        g("grant", 816, 514)
        digest = hashlib.sha256((work / "TeeWeave/mods/mod_center.luau").read_bytes()).hexdigest()
        if f"grant:mod.center:ui.manager={digest}" not in g.policy():
            raise RuntimeError("grant missing for this exact file")
        g("", 590, 84)
        g("mini", 105, 85, text="mini.view")
        g("plus", 1063, 304)
        if g.options("mini.view")["size"] != "101":
            raise RuntimeError("step button failed")
        g("corner", 785, 405)
        if g.options("mini.view")["corner"] != "2":
            raise RuntimeError("choice failed")
        g("slide", 678, 457, end=876)
        if not 195 <= int(g.options("mini.view")["gap_x"]) <= 260:
            raise RuntimeError("slider failed")
        g("default", 1022, 258)
        options = g.options("mini.view")
        if (options["size"], options["corner"], options["gap_x"]) != ("100", "1", "16"):
            raise RuntimeError("reset failed")
        g("", 590, 83)
        g("bubble", 127, 85, text="example.bubbles")
        g("on", 1047, 157)
        if "enabled:example.bubbles=1" not in g.policy():
            raise RuntimeError("enable failed")
        g("custom", 747, 460)
        g("return", 1014, 80)
        g("off", 1047, 157)
        if "enabled:example.bubbles=0" not in g.policy():
            raise RuntimeError("disable failed")
        g("original", 699, 80)
        g("center", 650, 80)
        g("", 590, 84)
        g("filter", 120, 82, text="复读机")
        g("consent", 1008, 161)
        if "qm.repeat" in g.policy():
            raise RuntimeError("a replacement page granted access by itself")
        g("cancel", 667, 561)
        g("", 1009, 159)
        g("confirmed", 822, 566)
        if not all(f"grant:qm.repeat:{p}=" in g.policy() for p in ("chat.send", "game.bind")):
            raise RuntimeError("host confirmation failed")
        g("clear", 589, 81)
        g("self", 114, 81, text="mod.center")
        g("stop", 1047, 157)
        if "enabled:mod.center=0" not in g.policy():
            raise RuntimeError("manager did not disable itself")
    # 观察页面深色底板。截图是实际游戏输出，不依赖菜单背景动画的具体帧。
    for label in ("start", "mini", "custom", "return", "original", "center", "filter", "clear", "stop"):
        with Image.open(work / (label + ".png")) as shot:
            def matches(pos, target):
                return all(abs(a - b) <= 3 for a, b in zip(shot.getpixel(pos), target))
            page = matches((407, 489), (21, 34, 53))
            if page != (label in ("mini", "return", "center", "filter", "clear")):
                raise RuntimeError("unexpected page after " + label)
            if label in ("filter", "clear") and matches((81, 317), (14, 26, 42)) != (label == "filter"):
                raise RuntimeError("search results did not update")
    print("PASS", driver, "manager grant, controls, custom panel, search, consent, built-in fallback, disable")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=["Vulkan", "OpenGL"], default="Vulkan")
    args = parser.parse_args()
    manager(args.build.resolve(), args.driver)
