-- id=best.air-jump
-- name=Best 二段跳光环
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=检测空中跳跃位的上升沿，脚下的光环向外扩散并淡出。
-- usage=在空中进行第二次跳跃即可看到光环。默认保留原版粒子，隐藏它们需额外授权过滤特效。
-- parameters=原版空中跳跃粒子、半径、持续毫秒、宽度、配色
-- tags=bc_air_jump
-- permissions=render.filter
-- needs=original|render.filter

local o = weave.options
local cfg = {
    original = o.choice("original", "原版空中跳跃粒子", 1, "保留|隐藏"),
    radius = o.slider("radius", "半径", 43, 15, 104),
    duration = o.slider("duration", "持续毫秒", 430, 100, 1300),
    width = o.slider("width", "宽度", 3, 1, 9),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

if weave.allowed("render.filter") then
    weave.on("render.filters",function()
        if cfg.original==2 then weave.render.hide("jump") end
    end)
end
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

local id, previous, x, y, age = -1, false, 0, 0, 2
weave.on("session.reset", function() id, previous, age = -1, false, 2 end)
weave.on("tick", function()
    local p = weave.world.actor(weave.game.local_id())
    if not p[1] then id, previous = -1, false return end
    local jump = bit32.band(p[10], 2) ~= 0
    if id == p[1] and jump and not previous then x, y, age = p[2], p[3] + 16, 0 end
    id, previous = p[1], jump
end)
weave.on("frame", function(dt) age += dt * 1000 / cfg.duration end)
weave.on("world.after_players", function()
    if age >= 1 then return end
    local r = (1 - 0.7 * (1 - age)^3) * cfg.radius
    local ax, ay = x + r, y
    for i = 1, 32 do
        local a = i * math.pi / 16
        local bx, by = x + r * math.cos(a), y + r * 0.28 * math.sin(a)
        stroke(ax, ay, bx, by, cfg.width * 3, colors[cfg.color] + math.floor((1 - age) * 48))
        stroke(ax, ay, bx, by, cfg.width, colors[cfg.color] + math.floor((1 - age) * 248))
        ax, ay = bx, by
    end
    flush()
end)
