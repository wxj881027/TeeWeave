-- id=qm.laser
-- name=Qm 脉冲激光
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=给当前连接快照中的激光加发光边缘、明亮内芯和可选的圆头。
-- usage=在世界中出现激光时生效。脉冲幅度为 0 时保留固定亮度，可调内芯宽度和端点形状。
-- parameters=脉冲速度 (%)、脉冲幅度 (%)、内芯宽度、线头、不透明度 (%)、配色
-- tags=qm_laser_enhanced

local o = weave.options
local cfg = {
    speed = o.slider("speed", "脉冲速度 (%)", 100, 10, 300),
    power = o.slider("power", "脉冲幅度 (%)", 40, 0, 100),
    width = o.slider("width", "内芯宽度", 3, 1, 12),
    caps = o.choice("caps", "线头", 1, "圆头|方头"),
    opacity = o.slider("opacity", "不透明度 (%)", 82, 0, 100),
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

weave.on("world.before_players", function()
    local beams = weave.world.objects(1)
    local power = (1 + math.sin(time * cfg.speed * 0.065) * cfg.power * 0.007) * cfg.opacity / 100
    local col = colors[cfg.color]
    for i = 1, #beams, 8 do
        local x, y, a, b = beams[i + 1], beams[i + 2], beams[i + 3], beams[i + 4]
        for k = 1, 4 do
            stroke(x, y, a, b, cfg.width + k * 4 * power, col + math.floor((5 - k) * 14 * power))
        end
        stroke(x, y, a, b, cfg.width, 0xFFFFFF00 + math.floor(cfg.opacity * 2.55))
        if cfg.caps == 1 then
            local r = cfg.width * 0.75
            d.rect(a - r, b - r, 2 * r, 2 * r, col + math.floor(cfg.opacity * 2.55), r)
            d.rect(x - r, y - r, 2 * r, 2 * r, col + math.floor(cfg.opacity * 2.55), r)
        end
    end
    flush()
end)
