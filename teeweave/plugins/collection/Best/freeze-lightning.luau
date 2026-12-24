-- id=best.freeze-lightning
-- name=Best 冻结闪电
-- version=1.0.0
-- default=0

-- 检测角色从可移动到冻结的变化，在冻结点落下闪电，触发一次后自然衰减。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "对象", 1, "自己|可见角色"),
    height = o.slider("height", "高度", 400, 100, 900),
    width = o.slider("width", "线宽 (%)", 100, 50, 200),
    branches = o.slider("branches", "分叉数", 3, 0, 8),
    flash = o.choice("flash", "冰霜火花", 1, "开|关"),
    duration = o.slider("duration", "持续毫秒", 390, 150, 1200),
    color = o.choice("color", "闪电颜色", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

local seen, strikes, now = {}, {}, 0
weave.on("session.reset", function() table.clear(seen) table.clear(strikes) now = 0 end)
weave.on("frame", function(dt) now += dt end)
local function bolt(x, y)
    local points = {}
    for j = 0, 15 do
        local w = j * 1.3 + 6
        points[j + 1] = {x + (if j == 0 then 0 else (math.random() * 2 - 1) * w), y - cfg.height * j / 15}
    end
    if #strikes >= 10 then table.remove(strikes, 1) end
    table.insert(strikes, {pos = points, start = now})
end
weave.on("tick", function(tick, switched)
    if switched then table.clear(seen) end
    for _, id in ipairs(weave.game.players()) do
        local p = weave.game.player(id)
        if p[8] ~= 1 or p[13] ~= 1 then seen[id] = nil continue end
        local frozen = p[9] == -1 or p[9] > tick
        if seen[id] == false and frozen and (cfg.scope == 2 or id == weave.game.local_id()) then bolt(p[11], p[12]) end
        seen[id] = frozen
    end
end)
weave.on("world.after_players", function()
    for n = #strikes, 1, -1 do
        local s = strikes[n]
        local age = (now - s.start) * 1000 / cfg.duration
        if age >= 1 then table.remove(strikes, n) continue end
        local opacity = (1 - age)^2
        local col = colors[cfg.color]
        local w = cfg.width / 100
        for j = 2, #s.pos do
            local a, b = s.pos[j - 1], s.pos[j]
            stroke(a[1], a[2], b[1], b[2], 12 * w, col + math.floor(65 * opacity))
            stroke(a[1], a[2], b[1], b[2], 4 * w, col + math.floor(230 * opacity))
            stroke(a[1], a[2], b[1], b[2], w, 0xFFFFFF00 + math.floor(249 * opacity))
        end
        for j = 1, cfg.branches do
            local a = s.pos[3 + (j * 5) % 12]
            local dx = (if j % 2 == 0 then 1 else -1) * (24 + j * 2)
            stroke(a[1], a[2], a[1] + dx, a[2] + 26, w, col + math.floor(180 * opacity))
            stroke(a[1] + dx, a[2] + 26, a[1] + dx * 1.3, a[2] + 70, w, col + math.floor(120 * opacity))
        end
        if cfg.flash == 1 then
            local origin = s.pos[1]
            for j = 1, 16 do
                local theta = j * 2.4
                local r = (30 + (j * 17) % 44) * math.sqrt(age)
                quad(origin[1] + math.cos(theta) * r, origin[2] + math.sin(theta) * r, 8, 2, theta, col + math.floor(255 * opacity))
            end
        end
    end
    flush()
end)
