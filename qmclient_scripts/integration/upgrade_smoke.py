"""在客户端中操作授权、DLL 信任和升级迁移。只使用工作区测试内容。"""
import argparse
import hashlib
from pathlib import Path
import shutil

from PIL import Image

from browser_smoke import ROOT, browser
from settings_smoke import wait_for


def table(path, values):
    path.parent.mkdir(exist_ok=True)
    path.write_text("".join(f"{key}={value.encode().hex()}\n" for key, value in values.items()), encoding="ascii")


def button_rows(path, x, start, stop, color=(33, 46, 61)):
    # 仅定位弹窗的可用按钮。结果通过读取实际策略、存储和脚本观察值断言。
    with Image.open(path) as shot:
        bands = []
        begin = None
        for y in range(start, stop + 1):
            if y < stop and all(abs(a - b) <= 3 for a, b in zip(shot.getpixel((x, y)), color)):
                if begin is None:
                    begin = y
            else:
                if begin is not None and y - begin >= 24:
                    bands.append((begin + y) // 2)
                begin = None
        return bands


def verify(build, driver):
    original = b"""-- id=test.upgrade
-- name=Migration
-- default=0
-- required=game.bind
-- permissions=game.bind
-- actions=ping|Ping

weave.options.slider("speed", "Speed", 3, 1, 9)
weave.on("game.binding", function() end)
print("TW_RECORD", weave.storage.read("note") or "private")
"""
    update = original + b"\n-- release 2\n"
    old_hash = hashlib.sha256(original).hexdigest()
    new_hash = hashlib.sha256(update).hexdigest()
    library = build / "teeweave/TwRuntimeFixture.dll"
    dll_hash = hashlib.sha256(library.read_bytes()).hexdigest()

    def setup(mods):
        (mods / "test-upgrade.luau").write_bytes(original)
        native = mods / "runtime"
        native.mkdir()
        shutil.copy2(library, native)
        (native / "manifest.ini").write_text(f"id=test.runtime\nlibrary={library.name}\ndefault=0\n", encoding="ascii")
        shutil.copy2(ROOT / "teeweave/plugins/collection/Arghena/animation.luau", mods)
        storage = mods.parent / "storage"
        table(storage / f"mod-test.upgrade-{old_hash}.dat",
              {"note": "imported", "tw.options": "speed=7\n", "tw.bindings": "ping 65 0\n"})
        table(storage / ("mod-arghena.mirror-" + "3"*64 + ".dat"),
              {"note": "must not transfer", "tw.options": "main=2\n", "tw.bindings": "ping 65 0\n"})

    with browser(build, driver, setup, timeout=85) as g:
        g("review", 130, 84, text="test.upgrade")
        g("before", 1024, 150)
        (g.work / "TeeWeave/mods/test-upgrade.luau").write_bytes(update)
        g("rejected", 852, 519)
        if "test.upgrade" in g.policy():
            raise RuntimeError("a file changed between opening and accepting consent")
        g("", 920, 84)
        g("", 1022, 159)
        g("granted", 836, 517)
        if f"grant:test.upgrade:game.bind={new_hash}" not in g.policy() or "TW_RECORD private" not in g.log():
            raise RuntimeError("wrong digest or private data restored before confirmation")
        g("permissions", 760, 249)
        # 在「权限与数据」页，先显示授权管理，再显示查找旧版数据。
        bands = button_rows(g.work / "permissions.png", 932, 270, 550)
        if len(bands) != 2:
            raise RuntimeError(f"expected permission and migration buttons, got {bands}")
        g("migration", 972, bands[1])
        toggles = button_rows(g.work / "migration.png", 821, 290, 527)
        if len(toggles) != 3:
            raise RuntimeError(f"expected independently selectable settings, keys and private data, got {toggles}")
        g("", 844, toggles[0])
        g("cancel", 663, 573)
        new_file = g.work / f"TeeWeave/storage/mod-test.upgrade-{new_hash}.dat"
        if new_file.is_file() or "TW_RECORD imported" in g.log():
            raise RuntimeError("cancel applied an import")
        g("", 968, bands[1])
        g("", 844, toggles[0])
        g("", 844, toggles[1])
        g("done", 820, 571)
        data = g.storage("test.upgrade", new_hash)
        if data != {"tw.options": "speed=7\n", "tw.bindings": "ping 65 0\n"} or "TW_RECORD imported" in g.log():
            raise RuntimeError(f"selection not respected: {data}")
        g("second", 963, bands[1])
        remaining = button_rows(g.work / "second.png", 821, 290, 527)
        if remaining != [toggles[2]]:
            raise RuntimeError("already imported options and keys should not be offered again")
        g("", 847, toggles[2])
        g("private", 828, 571)
        wait_for(lambda: "TW_RECORD imported" in g.log(), "approved records not visible in the restarted script")
        if g.storage("test.upgrade", new_hash).get("note") != "imported":
            raise RuntimeError("private import missing")
        g("", 715, 82)
        g("", 188, 80, text="arghena.mirror")
        g("", 1017, 154)
        g("replacement", 857, 519)
        g("mappings", 749, 246)
        links = button_rows(g.work / "mappings.png", 931, 270, 553)
        g("previous", 986, links[-1])
        choices = button_rows(g.work / "previous.png", 821, 290, 527)
        if len(choices) != 1:
            raise RuntimeError("cross-ID import should offer compatible settings only")
        g("", 835, choices[0])
        g("carried", 855, 570)
        values = g.storage("arghena.animation")
        if set(values) != {"tw.options"} or g.options("arghena.animation")["mirror_main"] != "2":
            raise RuntimeError("failed to map a compatible option or crossed a privacy boundary")
        g("", 718, 83)
        g("", 133, 81, text="test.runtime")
        g("dll", 1027, 155)
        g("", 850, 571)
        if "trust:test.runtime" in g.policy():
            raise RuntimeError("unacknowledged native code was trusted")
        consent = button_rows(g.work / "dll.png", 361, 320, 521)
        g("acknowledged", 549, consent[0])
        g("trusted", 828, 567)
        if "trust:test.runtime=" + dll_hash not in g.policy():
            raise RuntimeError("trust not bound to reviewed DLL")
        g.send("tw_list")
        wait_for(lambda: "test.runtime | active" in g.log(), "native runtime not loaded after approval")
        g("", 766, 248)
        g("revoke", 1007, 294)
        g("revoked", 829, 572)
        if "trust:test.runtime" in g.policy() or "enabled:test.runtime=0" not in g.policy():
            raise RuntimeError("revocation did not disable and remove native trust")
        wait_for(lambda: "runtime stopped" in g.log(), "native runtime not stopped")
    print("PASS", driver, "changed file rejected, separate preferences, bindings and data, merged IDs, trust and revoke")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=["Vulkan", "OpenGL"], default="Vulkan")
    args = parser.parse_args()
    verify(args.build.resolve(), args.driver)
