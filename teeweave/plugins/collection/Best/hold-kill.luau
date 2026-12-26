-- id=best.hold-kill
-- name=Best 长按自杀
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=按住专用动作键达到设定时间才请求一次自杀。提前松开、切人、死亡或失去焦点时取消。
-- usage=给「长按自杀」绑定空闲键。只影响这个绑定，不替换原版 kill，不绕过其他自杀保护。
-- parameters=长按秒数
-- tags=bc_hold_kill
-- permissions=game.bind,game.kill
-- required=game.bind,game.kill
-- actions=best.kill|长按自杀

local o = weave.options
local cfg = {
    seconds = o.slider("seconds", "长按秒数", 3, 1, 10),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.kill") then print("等待授权 game.kill") return end

local start,id
local function reset() start,id = nil,nil end
weave.on("session.reset",reset)
weave.on("game.binding_lost",reset)
weave.on("game.death",function(v) if v == id then reset() end end)
weave.on("game.binding",function(key,down)
    if key ~= "best.kill" then return end
    if not down then reset() return end
    local c = weave.world.clock()
    if c[6] and c[7] == 0 and weave.world.actor(c[4+c[6]])[1] and not start then start,id = c[1],c[4+c[6]] end
end)
weave.on("tick",function(tick,swapped)
    if not start then return end
    local c = weave.world.clock()
    if swapped or tick < start or not c[6] or c[4+c[6]] ~= id or not weave.world.actor(id)[1] or
        weave.game.race()[3] ~= 0 then reset() return end
    if tick-start >= cfg.seconds*c[2] then reset() weave.game.kill() end
end)
