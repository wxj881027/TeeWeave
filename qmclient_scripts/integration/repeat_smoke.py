"""在回环服验证从搜索和绑定到实际复读的路径。只用测试用户自己的聊天。"""
import argparse
from pathlib import Path
import shutil

from browser_smoke import ROOT, browser
from settings_smoke import wait_for
from world_smoke import local_server


def setup(mods):
    shutil.copy2(ROOT / "teeweave/plugins/collection/Qm/repeat.luau", mods)
    (mods / "observe.luau").write_text("""
-- id=test.observe
local ready = false
weave.on("tick", function()
    if ready then return end
    local actor = weave.localPlayer()
    if actor then
        assert(actor.id == weave.game.local_id() and actor.position.x and actor.position.y)
        ready = true
        print("TW_PLAYER")
    end
end)
weave.on("chat.message", function(id, message)
    if id == weave.game.local_id() and message == "TW_ECHO_SAMPLE" then print("TW_PUBLIC_COPY") end
end)
""", encoding="utf-8")


def verify(build, driver):
    with browser(build, driver, setup, timeout=70) as g:
        g("found", 165, 82, text="连按窗口")
        g("consent", 1025, 157)
        g("enabled", 838, 568)
        g("", 924, 425)
        g("bound", key="F8")
        g("own", 874, 601)
        if g.options("qm.repeat")["own"] != "1" or not g.storage("qm.repeat").get("tw.bindings"):
            raise RuntimeError("the test needs an in-game shortcut and own-message opt-in")
        # 重建实例，避免只验证刚在设置页编辑过的内存状态。
        g("", 1022, 159)
        g("restored", 1022, 159)
        if "enabled:qm.repeat=1" not in g.policy():
            raise RuntimeError("re-enable did not reuse the player's same-digest grants")
        with local_server(build, g.work, g.env) as port:
            g.send(f"connect 127.0.0.1:{port}")
            wait_for(lambda: "TW_PLAYER" in g.log(), "local player is missing", 15)
            g.send("say TW_ECHO_SAMPLE")
            wait_for(lambda: "TW_PUBLIC_COPY" in g.log(), "missing original chat")
            g("", key="F8", repeat=True)
            if g.log().count("TW_PUBLIC_COPY") != 1:
                raise RuntimeError("a held key triggered a second press")
            g("", key="F8")
            wait_for(lambda: g.log().count("TW_PUBLIC_COPY") >= 2, "the second press did not repeat the message")
            marker = len(g.log())
            g.send("tw_disable qm.repeat")

            def disabled():
                # 目录策略在下一帧刷新。同步发送的第一条 tw_list 仍可能看到旧实例。
                g.send("tw_list")
                return "qm.repeat | disabled" in g.log()[marker:]

            wait_for(disabled, "could not disable the selected mod")
            g("", key="F8")
            g("", key="F8")
            if g.log().count("TW_PUBLIC_COPY") != 2:
                raise RuntimeError("received extra public messages")
            g.send("disconnect")
    print("PASS", driver, "search before load, consent, key binding, persisted opt-in, held key, exactly one repeat, disable")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=["Vulkan", "OpenGL"], default="Vulkan")
    args = parser.parse_args()
    verify(args.build.resolve(), args.driver)
