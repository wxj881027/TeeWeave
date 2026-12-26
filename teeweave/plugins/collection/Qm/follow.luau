-- id=qm.follow
-- name=Qm 跨服跟随
-- version=1.1.0
-- default=0
-- category=组队与社交
-- description=持续跟随选定玩家到公开服，换服会中断本局并断开分身。查不到唯一目标、满服或密码服时等待。
-- usage=在任一输入框填写完整昵称或本服玩家编号（如 5），点该行「跟随」。找到唯一可加入的目标服时会直接换服，即使正在计时、练习或已连分身，也会断开当前连接。要取消，点空白输入框右侧的「停止」或禁用插件。手动断开也会停止。
-- parameters=找到目标后延迟（秒）
-- tags=qm_friend_auto_follow
-- permissions=network.follow
-- required=network.follow
-- texts=follow|完整昵称,player|本服玩家编号

local o = weave.options
local cfg = {
    delay = o.slider("delay", "找到目标后延迟（秒）", 0, 0, 30),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("network.follow") then print("等待授权 network.follow") return end

local follow = weave.follow
local last
local hints = {
    [0] = "等待公开名单中出现目标",
    [1] = "已在同服",
    [2] = "有同名玩家，等待唯一匹配",
    [3] = "目标服已满，等待空位",
    [4] = "目标服需要密码，请手动连接",
    [5] = "找到目标服务器",
}

weave.on("options.text", function(key, value)
    if key ~= "follow" and key ~= "player" then return end
    if value == "-" then
        follow.stop()
        last = nil
        print("已停止跨服跟随")
        return
    end
    if follow.watch() then
        last = nil
        print("已选择目标，换服时会断开本体和分身")
    else
        print("未更改目标。请检查完整昵称或当前服务器的玩家 ID，不能选自己。")
    end
end)

weave.on("follow.update", function(state, seconds)
    if state ~= last then
        print(hints[state] or "等待名单更新")
        last = state
    end
    if state == 5 and seconds >= cfg.delay then follow.connect() end
end)
