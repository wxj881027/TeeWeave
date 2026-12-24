-- id=arghena.hook-trail
-- name=Arghena 钩头拖尾
-- version=1.0.0
-- default=0

-- 记录钩头的移动轨迹，收钩后逐渐消失。
local o = weave.options
local cfg = {
    others = o.choice("others", "范围", 1, "自己|所有人"),
    width = o.slider("width", "宽度", 8, 1, 32),
    length = o.slider("length", "轨迹长度", 18, 5, 150),
    opacity = o.slider("opacity", "不透明度 (%)", 80, 0, 100),
    fade = o.choice("fade", "渐隐", 1, "开|关"),
    taper = o.choice("taper", "收尖", 1, "开|关"),
    mode = o.choice("mode", "颜色来源", 1, "固定色|按玩家|彩虹"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    linger = o.slider("linger", "收钩后保留（秒）", 0, 0, 30),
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
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end

-- 按时间而非渲染帧采样。远距离瞬移和换图时断开历史，避免画出跨地图直线。
local paths, t, sample = {}, 0, 0
weave.on("session.reset", function() table.clear(paths) t, sample = 0, 0 end)
weave.on("frame", function(dt) t += dt end)
weave.on("world.before_players", function()
    local a = weave.world.actors()
    local me = weave.game.local_id()
    local step = 1 / 60
    local add = t >= sample
    if add then sample = t + step - math.min(step * 0.5, t - sample) end
    for i = 1, #a, 18 do
        local id = a[i]
        if cfg.others == 1 and me ~= id then continue end
        if a[i + 10] <= 0 then continue end
        local x, y = a[i + 11], a[i + 12]
        local path = paths[id]
        if not path then path = {} paths[id] = path end
        local last = path[#path]
        if last and (math.abs(x - last[1]) + math.abs(y - last[2]) > 280 or t - last[3] > 0.16) then
            table.clear(path)
            last = nil
        end
        if add or not last then
            if last and last[1] == x and last[2] == y then last[3] = t
            else table.insert(path, {x, y, t}) end
        end
    end
    for id, path in pairs(paths) do
        local life = cfg.length / 60
        local newest = path[#path]
        local linger = math.max(0, t - newest[3] - 0.04)
        local age = math.max(0, linger - cfg.linger)
        if age > life or (cfg.others == 1 and id ~= me) then paths[id] = nil continue end
        local clock = t - math.min(cfg.linger, linger)
        while #path > 1 and (#path > cfg.length or clock - path[2][3] > life) do table.remove(path, 1) end
        for j = #path, 2, -1 do
            local p, prev = path[j], path[j - 1]
            local fade = math.clamp(1 - (clock - p[3]) / life, 0, 1)
            local rgb = if cfg.mode == 1 then colors[cfg.color] elseif cfg.mode == 2 then hue(id * 0.382) else hue(t * 0.28 + fade * 0.6)
            local alpha = math.floor(cfg.opacity * 2.55 * (if cfg.fade == 1 then fade else 1))
            local width = cfg.width * (if cfg.taper == 1 then math.max(0.04, fade) else 1)
            stroke(prev[1], prev[2], p[1], p[2], width, rgb + alpha)
        end
    end
    flush()
end)
