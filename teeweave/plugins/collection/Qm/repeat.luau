-- id=qm.repeat
-- name=Qm 双击复读
-- version=1.0.0
-- default=0
-- permissions=game.input,chat.send

-- 在设定时间内按两次绑定键，复读最近一条公开聊天。跳过私聊、队聊、命令和过期内容。
-- 操作 绑定 +tw_action qm.repeat。两次按键之间出现新的可复读消息时，重新计数。
local o = weave.options
local cfg = {
    window = o.slider("window", "连按窗口 (毫秒)", 1000, 200, 1500),
    timeout = o.slider("timeout", "保留秒数", 20, 2, 120),
    own = o.choice("own", "复读自己的消息", 2, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("chat.send") then print("等待授权 chat.send") return end

local line,at,last
weave.on("session.reset",function() line,at,last = nil,nil,nil end)
weave.on("control.lost",function() last = nil end)
weave.on("chat.message",function(id,msg)
    if id < 0 or #msg == 0 or string.find(msg,"^%s*/") then line,last = nil,nil return end
    local c = weave.world.clock()
    if cfg.own == 2 and (id == c[4] or id == c[5]) then return end
    line,at,last = msg,c[1],nil
end)
weave.on("game.action",function(action,down)
    if action ~= "qm.repeat" or not down or not line then return end
    local c = weave.world.clock()
    if not at or not c[1] or c[1] < at or c[1]-at > cfg.timeout*c[2] then line,last = nil,nil return end
    local t = (c[1]+c[3])*1000/c[2]
    if last and t-last >= 30 and t-last <= cfg.window then
        if weave.chat.send(line) then line = nil end
        last = nil
    else last = t end
end)
