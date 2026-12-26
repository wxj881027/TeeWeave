-- id=entity.auto-dummy
-- name=Entity 进服连接分身
-- version=1.1.0
-- default=0
-- category=游戏工具
-- description=进入可操作状态后尝试连接一次分身，只连接当前服务器。手动断开后不自动重连。
-- usage=只需授予 network.dummy。需要自动切回本体时再授权 game.dummy。
-- parameters=进入后等待 (毫秒)、连接后控制
-- tags=ec_auto_dummy_connect
-- permissions=network.dummy,game.dummy
-- required=network.dummy
-- needs=stay|game.dummy

local o = weave.options
local cfg = {
    delay = o.slider("delay", "进入后等待 (毫秒)", 1200, 100, 10000),
    stay = o.choice("stay", "连接后控制", 1, "沿用原版|切回本体"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("network.dummy") then print("等待授权 network.dummy") return end

local since,attempt,seen
weave.on("session.reset",function() since,attempt,seen = nil,nil,nil end)
weave.on("tick",function(tick)
    local c = weave.world.clock()
    if not c[5] or c[7] == 1 or c[4] < 0 or seen then return end
    if c[5] >= 0 then
        if attempt and cfg.stay == 2 and weave.allowed("game.dummy") and c[6] == 1 and tick-attempt < 10*c[2] then weave.control.swap() end
        seen = true
        return
    end
    if attempt or not weave.world.actor(c[4])[1] then return end
    if not since or tick < since then since = tick end
    if tick-since >= cfg.delay*c[2]/1000 and weave.game.connect_dummy() then attempt = tick end
end)
