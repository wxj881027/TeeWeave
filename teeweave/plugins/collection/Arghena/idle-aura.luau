-- id=arghena.idle-aura
-- name=Arghena 驻足星环
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=角色停下后逐渐浮现粒子环，移动后淡出。按游戏时间推进，切换控制角色后重新计时。
-- usage=保持角色静止到设定延迟后出现。可设置停留阈值、环半径和粒子数量。换手时重新等待。
-- parameters=显示条件、静止时间（秒）、半径、粒子数量、转速 (%)、不透明度 (%)、色彩、配色
-- tags=tc_arghena_idle_aura

local o = weave.options
local cfg = {
    idle = o.choice("idle", "显示条件", 1, "静止后|始终"),
    delay = o.slider("delay", "静止时间（秒）", 2, 1, 30),
    radius = o.slider("radius", "半径", 34, 8, 260),
    count = o.slider("count", "粒子数量", 14, 2, 120),
    speed = o.slider("speed", "转速 (%)", 100, 10, 300),
    opacity = o.slider("opacity", "不透明度 (%)", 70, 0, 100),
    mode = o.choice("mode", "色彩", 1, "渐变|流动彩虹|固定"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local d = weave.draw
local batch = {}
local function flush()
    if #batch > 0 then d.sprites(batch) table.clear(batch) end
end
local function quad(x, y, w, h, angle, rgba)
    local n = #batch
    if n == 6144 then flush() n = 0 end
    batch[n + 1], batch[n + 2], batch[n + 3] = x, y, w
    batch[n + 4], batch[n + 5], batch[n + 6] = h, angle, rgba
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end

local time, still, alpha, id = 0, 0, 0, -1
weave.on("session.reset", function() time, still, alpha, id = 0, 0, 0, -1 end)
weave.on("frame", function(dt)
    local me = weave.game.local_id()
    if id ~= me then id, still, alpha = me, 0, 0 end
    if me < 0 then return end
    local p = weave.world.actor(me)
    if not p[1] then alpha, still = 0, 0 return end
    time += dt
    still = if math.abs(p[4]) + math.abs(p[5]) < 0.2 and p[7] == 0 then still + dt else 0
    local target = if cfg.idle == 2 or still >= cfg.delay then 1 else 0
    alpha += (target - alpha) * (1 - math.exp(-7 * dt))
end)
weave.on("world.before_players", function()
    if alpha < 0.01 then return end
    local p = weave.world.actor(id)
    if #p == 0 then return end
    for i = 1, cfg.count do
        local angle = time * cfg.speed / 100 + 6.283185 * i / cfg.count
        local z = (math.sin(angle) + 1) * 0.5
        local x = p[2] + math.cos(angle) * cfg.radius
        local y = p[3] + math.sin(angle) * cfg.radius * 0.57 + math.sin(3 * angle + time * 2) * 5
        local color = if cfg.mode == 2 then hue(angle / 6.283185) elseif cfg.mode == 3 then colors[cfg.color] else colors[1 + (i % 3)]
        local a = cfg.opacity * 2.55 * alpha
        quad(x, y, 8 + 8 * z, 8 + 8 * z, angle, color + math.floor(a * 0.13))
        quad(x, y, 2 + z, 2 + z * 3, angle, color + math.floor(a))
    end
    flush()
end)
