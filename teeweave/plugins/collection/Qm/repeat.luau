-- id=qm.repeat
-- name=Qm 双击复读
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=在设定时间内按两次绑定键，复读最近一条公开聊天。跳过私聊、队聊、命令和过期内容。
-- usage=授权按键和发送公开聊天。给「双击复读」绑定空闲键。收到可复读的公开消息后，在连按窗口内按下、松开、再按下。长按不会复读，出现新的可复读消息时重新计数。
-- parameters=连按窗口 (毫秒)、保留秒数、复读自己的消息
-- tags=qm_repeat_enabled qm_repeat 复读机 重复聊天
-- permissions=game.bind,chat.send
-- required=game.bind,chat.send
-- actions=qm.repeat|双击复读

local o = weave.options
local cfg = {
    window = o.slider("window", "连按窗口 (毫秒)", 1000, 200, 1500),
    timeout = o.slider("timeout", "保留秒数", 20, 2, 120),
    own = o.choice("own", "复读自己的消息", 2, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("chat.send") then print("等待授权 chat.send") return end

local line, at, last
local held = false
local function release()
    last, held = nil, false
end
weave.on("session.reset", function()
    line, at = nil, nil
    release()
end)
weave.on("game.binding_lost", release)
weave.on("chat.message", function(id, msg)
    if id < 0 or #msg == 0 or string.find(msg, "^%s*/") then
        line, at, last = nil, nil, nil
        return
    end
    local c = weave.world.clock()
    if cfg.own == 2 and (id == c[4] or id == c[5]) then return end
    line, at, last = msg, c[1], nil
end)
weave.on("game.binding", function(action, down)
    if action ~= "qm.repeat" or held == down then return end
    held = down
    if not down or not line then return end
    local c = weave.world.clock()
    if not at or not c[1] or not c[2] or c[2] <= 0 or c[1] < at or c[1] - at > cfg.timeout * c[2] then
        line, at, last = nil, nil, nil
        return
    end
    local now = (c[1] + c[3]) * 1000 / c[2]
    if last and now - last >= 30 and now - last <= cfg.window then
        if weave.chat.send(line) then line, at = nil, nil end
        last = nil
    else
        last = now
    end
end)
