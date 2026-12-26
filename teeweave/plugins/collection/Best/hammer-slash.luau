-- id=best.hammer-slash
-- name=Best 锤击弧光
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=抡锤时按角色瞄准方向画一段有宽度变化的弧光。
-- usage=选择角色范围后挥锤，半径和厚度决定弧光大小。默认保留原版粒子，隐藏它们需额外授权过滤特效。
-- parameters=原版锤击粒子、半径、厚度、持续毫秒、对象、配色
-- tags=bc_hammer_slash
-- permissions=render.filter
-- needs=original|render.filter

local o = weave.options
local cfg = {
    original = o.choice("original", "原版锤击粒子", 1, "保留|隐藏"),
    radius = o.slider("radius", "半径", 46, 18, 90),
    width = o.slider("width", "厚度", 7, 1, 16),
    duration = o.slider("duration", "持续毫秒", 210, 80, 600),
    scope = o.choice("scope", "对象", 1, "自己|所有人"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

if weave.allowed("render.filter") then
    weave.on("render.filters",function()
        if cfg.original==2 then weave.render.hide("hammer") end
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

weave.on("world.after_players", function()
    local a, t = weave.world.actors(), weave.world.clock()
    for i = 1, #a, 18 do
        local age = (t[1] + t[3] - a[i + 8]) * 1000 / (t[2] * cfg.duration)
        if a[i + 7] ~= 0 or a[i + 8] == 0 or age < 0 or age >= 1 then continue end
        if cfg.scope == 1 and a[i] ~= weave.game.local_id() then continue end
        local ax, ay
        for j = 0, 22 do
            local k = j / 22
            local angle = a[i + 5] + (k - 0.5) * 2.2 + (age - 0.5) * 0.68
            local r = cfg.radius * (0.84 + 0.2 * age)
            local x, y = a[i + 1] + math.cos(angle) * r, a[i + 2] + math.sin(angle) * r
            if ax then
                local taper = math.sin(math.pi * (k - 0.02))
                stroke(ax, ay, x, y, taper * cfg.width, colors[cfg.color] + math.floor(235 * (1 - age)))
                stroke(ax, ay, x, y, taper * cfg.width * 0.35, 0xFFFFFF00 + math.floor(214 * (1 - age)))
            end
            ax, ay = x, y
        end
    end
    flush()
end)
