-- id=example.comet
-- name=星屑拖尾
-- version=1.1.0
-- author=TeeWeave
-- category=世界特效
-- description=移动时洒下带碰撞的星屑，可以改变粒子密度、配色与速度。
-- usage=进入地图并移动角色。高帧率下可降低粒子数量，或缩短持续时间。
-- parameters=粒子数量、粒子大小、持续时间、散开速度、不透明度、配色
-- tags=粒子 拖尾 星尘

-- 每粒子取三个碰撞样本，一批最多 2048 点。
local o = weave.options
local settings = {
    count = o.slider("count", "粒子数量", 500, 1, 682),
    size = o.slider("size", "粒子大小 (%)", 100, 25, 250),
    life = o.slider("life", "持续时间 (%)", 100, 25, 300),
    speed = o.slider("speed", "散开速度 (%)", 100, 10, 250),
    opacity = o.slider("opacity", "不透明度 (%)", 68, 0, 100),
    colors = o.choice("colors", "配色", 1, "金蓝|桃粉|薄荷|火焰"),
}
local palettes = {
    {0xFFE79E00, 0x84E6FF00}, {0xFFE3F300, 0xF58BC300},
    {0xDFED8B00, 0x75F5C000}, {0xFFCE5700, 0xFF624D00},
}
local STEP = 1 / 120
local particles = table.create(settings.count)
-- numbers 参数可直接使用普通数字表。大批量绘制时，也可以复用 f64 缓冲区。
local STRIDE = 6 * 8
local probes = buffer.create(settings.count * STRIDE)
local sprites = buffer.create(settings.count * STRIDE)
local owner, elapsed = -1, 0
local originX, originY = 0, 0

local function reset()
    owner, elapsed = -1, 0
end

local function spawn(p, x, y, warm)
    local angle = math.random() * math.pi * 2
    local speed = (15 + math.random() * 95) * settings.speed / 100
    p.x, p.y, p.prevX, p.prevY = x, y, x, y
    p.vx, p.vy = math.cos(angle) * speed, math.sin(angle) * speed - 65
    p.spin, p.angle = math.random() * 8 - 4, angle
    p.duration = (0.4 + math.random() * 0.75) * settings.life / 100
    p.life = p.duration * (if warm then math.random() else 1)
    p.rgb = palettes[settings.colors][if math.random() < 0.28 then 1 else 2]
end

-- 外观只在模拟步变化。高帧率下只需插值位置，复用上一轮的尺寸、旋转和颜色。
local function appearance(n, p)
    local alpha = p.life / p.duration
    buffer.writef64(sprites, n + 16, (1.5 + alpha * 3) * settings.size / 100)
    buffer.writef64(sprites, n + 24, (1 + alpha) * settings.size / 100)
    buffer.writef64(sprites, n + 32, p.angle)
    buffer.writef64(sprites, n + 40, p.rgb + math.floor(alpha * settings.opacity * 2.55))
end

local function step(x, y)
    for i, p in ipairs(particles) do
        p.life -= STEP
        if p.life <= 0 then
            spawn(p, x, y, false)
        end
        p.vy += 210 * STEP
        p.angle += p.spin * STEP
        p.prevX, p.prevY = p.x, p.y
        local nextX, nextY = p.x + p.vx * STEP, p.y + p.vy * STEP
        local n = (i - 1) * STRIDE
        appearance(n, p)
        buffer.writef64(probes, n, nextX)
        buffer.writef64(probes, n + 8, p.y)
        buffer.writef64(probes, n + 16, p.x)
        buffer.writef64(probes, n + 24, nextY)
        buffer.writef64(probes, n + 32, nextX)
        buffer.writef64(probes, n + 40, nextY)
    end

    local hits = weave.map.solids(probes)
    for i, p in ipairs(particles) do
        local n = (i - 1) * 3
        local hitX, hitY = hits[n + 1] == 1, hits[n + 2] == 1
        if hits[n + 3] == 1 and not hitX and not hitY then
            hitX, hitY = true, true
        end
        if hitX then p.vx *= -0.58 else p.x += p.vx * STEP end
        if hitY then p.vy *= -0.58 else p.y += p.vy * STEP end
    end
end

weave.on("options.changed", function(key, value)
    settings[key] = value
    -- 数量变化时才重建连续缓冲区，不让旧粒子占用新的批次。
    if key == "count" then
        particles = table.create(value)
        probes = buffer.create(value * STRIDE)
        sprites = buffer.create(value * STRIDE)
    end
    reset()
end)

weave.on("session.reset", reset)
weave.on("frame", function(dt)
    -- 卡顿或拖动回放后限制补算量。
    elapsed = math.clamp(elapsed + dt, 0, 4 * STEP)
end)

weave.on("world.before_players", function()
    local id = weave.game.local_id()
    local player = weave.game.player(id)
    if player[8] ~= 1 then
        reset()
        return
    end
    local x, y = player[1], player[2]
    if owner ~= id or (x - originX)^2 + (y - originY)^2 > 400^2 then
        owner = id
        for i = 1, settings.count do
            local p = particles[i] or {}
            spawn(p, x, y, true)
            particles[i] = p
            appearance((i - 1) * STRIDE, p)
        end
    end
    originX, originY = x, y
    while elapsed >= STEP do
        step(x, y)
        elapsed -= STEP
    end

    local blend = elapsed / STEP
    for i, p in ipairs(particles) do
        local n = (i - 1) * STRIDE
        buffer.writef64(sprites, n, p.prevX + (p.x - p.prevX) * blend)
        buffer.writef64(sprites, n + 8, p.prevY + (p.y - p.prevY) * blend)
    end
    weave.draw.sprites(sprites)
end)
