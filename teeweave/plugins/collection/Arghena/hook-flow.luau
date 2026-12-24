-- id=arghena.hook-flow
-- name=Arghena 钩链流光
-- version=1.0.0
-- default=0

-- 沿甩钩和挂钩的实际钩链移动高亮，支持主身、分身与其他可见玩家。
local o = weave.options
local cfg = {
    rate = o.slider("rate", "速度 (%)", 100, 10, 400),
    mode = o.choice("mode", "方向", 1, "向外|向内"),
    scope = o.choice("scope", "显示对象", 2, "当前|主身和分身|所有人"),
    spacing = o.slider("spacing", "光带间距", 38, 14, 96),
    width = o.slider("width", "光带宽度", 4, 1, 14),
    opacity = o.slider("opacity", "亮度 (%)", 90, 0, 100),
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local colors = {0x2FEBFF00, 0xFF61D900, 0xFFED4D00}
weave.on("world.after_players", function()
    local t, a = weave.world.clock(), weave.world.actors()
    for i = 1, #a, 18 do
        if a[i + 10] <= 0 then continue end
        if cfg.scope == 1 and a[i] ~= weave.game.local_id() or cfg.scope == 2 and a[i] ~= t[4] and a[i] ~= t[5] then continue end
        local x, y = a[i + 1], a[i + 2]
        local dx, dy = a[i + 11] - x, a[i + 12] - y
        local distance = math.sqrt(dx * dx + dy * dy)
        if distance < 18 then continue end
        local phase = time * cfg.rate * 1.7 * (if cfg.mode == 1 then 1 else -1)
        local start = 16 + phase % cfg.spacing
        for u = start, math.min(distance, 3200), cfg.spacing do
            local q = math.min(u + cfg.spacing * 0.45, distance)
            local rgb = colors[1 + math.floor((u - phase) / cfg.spacing) % 3]
            local ax, ay = x + dx * u / distance, y + dy * u / distance
            local bx, by = x + dx * q / distance, y + dy * q / distance
            stroke(ax, ay, bx, by, cfg.width * 2, rgb + math.floor(cfg.opacity * 0.49))
            stroke(ax, ay, bx, by, cfg.width, rgb + math.floor(cfg.opacity * 2.55))
        end
    end
    flush()
end)
