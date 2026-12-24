-- id=best.rocket-glow
-- name=Best 榴弹辉光
-- version=1.0.0
-- default=0

-- 给可见榴弹添加光晕，按调参区的重力曲线计算弹体位置。
local o = weave.options
local cfg = {
    mode = o.choice("mode", "模式", 1, "经典|棱镜|脉冲|水晶"),
    power = o.slider("power", "亮度 (%)", 50, 0, 100),
    size = o.slider("size", "半径", 22, 7, 65),
    color = o.choice("color", "配色", 2, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local function at(p, i, t)
    local u = p[i + 11] * t
    return p[i + 1] + p[i + 3] * u, p[i + 2] + p[i + 4] * u + p[i + 10] * u * u / 10000
end
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

weave.on("world.before_players", function()
    local p, t = weave.world.objects(2), weave.world.clock()
    for i = 1, #p, 12 do
        if p[i + 6] ~= 3 then continue end
        local age = (t[1] - 1 + t[3] - p[i + 5]) / t[2]
        if age < 0 or age > 10 then continue end
        local x, y = at(p, i, age)
        local r = cfg.size * (if cfg.mode == 3 then 1 + 0.24 * math.sin(time * 13) else 1)
        for j = 1, 6 do
            local col = if cfg.mode == 2 then hue(time * 0.5 + j / 10) else colors[cfg.color]
            local size = r * j / 6
            if cfg.mode == 4 then quad(x, y, size * 1.4, size * 1.4, time + j * 0.37, col + math.floor(cfg.power * 0.46))
            else d.rect(x - size, y - size, 2 * size, 2 * size, col + math.floor((7 - j) * cfg.power * 0.14), size) end
        end
    end
    flush()
end)
