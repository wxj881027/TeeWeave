-- id=best.weather
-- name=Best 天气
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=用世界坐标生成雪、斜雨、萤火或浮尘，视角移动时保留景深。
-- usage=在世界画面中选择天气类型和形状。数量影响密度，角度和速度影响飘落方向与快慢。
-- parameters=天气、密度 (%)、大小 (%)、速度 (%)、雨倾角、雪花样式、不透明度 (%)
-- tags=bc_weather

local o = weave.options
local cfg = {
    type = o.choice("type", "天气", 1, "雪|雨|萤火|浮尘"),
    amount = o.slider("amount", "密度 (%)", 100, 25, 300),
    size = o.slider("size", "大小 (%)", 100, 25, 300),
    speed = o.slider("speed", "速度 (%)", 100, 25, 300),
    angle = o.slider("angle", "雨倾角", 5, -75, 75),
    shape = o.choice("shape", "雪花样式", 1, "结晶|雪点"),
    opacity = o.slider("opacity", "不透明度 (%)", 76, 5, 100),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local seed = {}
for i = 1, 480 do
    seed[i] = {math.random(), math.random(), 0.38 + math.random() * 0.62, math.random() * 6.28}
end
weave.on("world.before_players", function()
    local view = weave.world.bounds()
    if not view[1] then return end
    local w, h = view[3] - view[1] + 52, view[4] - view[2] + 52
    local t = time * cfg.speed / 100
    local angle = math.rad(cfg.angle)
    for i = 1, math.floor(cfg.amount * 1.6) do
        local p = seed[i]
        local z = p[3]
        local a = math.floor(cfg.opacity * 2.55 * z)
        local s = cfg.size * z / 100
        local u, v = p[1] * w - view[1] * z, p[2] * h - view[2] * z
        local spin = p[4] + t * z
        if cfg.type == 2 then
            u += t * z * math.sin(angle) * 710
            v += t * z * math.cos(angle) * 710
        elseif cfg.type == 1 then
            u += math.sin(spin) * z * 40 + t * z * 15
            v += (z * 60 + 17) * t
        else
            u += math.cos(spin * 0.69) * 53 + t * z * 10
            v += math.sin(spin) * 37 - t * z * 7
        end
        local x, y = view[1] - 26 + u % w, view[2] - 26 + v % h
        if cfg.type == 1 then
            if cfg.shape == 1 then
                for j = 0, 2 do quad(x, y, 8 * s, 1.1 * s, spin + j * math.pi / 3, 0xEBFCFF00 + a) end
            else quad(x, y, 3 * s, 3 * s, spin, 0xFBFEFF00 + a) end
        elseif cfg.type == 2 then
            quad(x, y, 1.5 * s, 24 * s, -angle, 0xB5DEFF00 + math.floor(a * 0.69))
        elseif cfg.type == 3 then
            local power = math.floor(a * (0.6 + 0.4 * math.sin(spin * 2)))
            quad(x, y, 13 * s, 13 * s, spin, 0xC6FF5400 + math.floor(power * 0.14))
            quad(x, y, 4 * s, 3 * s, spin, 0xEAFF8800 + power)
        else quad(x, y, 2 * s, 2 * s, spin, 0xFFE1AA00 + a) end
    end
    flush()
end)
