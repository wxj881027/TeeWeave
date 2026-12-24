-- id=example.comet
-- name=星屑拖尾

-- 每粒子取三个碰撞样本，一批最多 2048 点。改这个数字后重新加载脚本。
local COUNT = 500
assert(COUNT >= 1 and COUNT <= 682 and COUNT % 1 == 0, "COUNT must be an integer from 1 to 682")
local STEP = 1 / 120
local particles = table.create(COUNT)
-- numbers 参数可直接使用普通数字表。大批量绘制时，也可以复用 f64 缓冲区。
local STRIDE = 6 * 8
local probes = buffer.create(COUNT * STRIDE)
local sprites = buffer.create(COUNT * STRIDE)
local owner, elapsed = -1, 0
local originX, originY = 0, 0

local function reset()
    owner, elapsed = -1, 0
end

local function spawn(p, x, y, warm)
    local angle = math.random() * math.pi * 2
    local speed = 15 + math.random() * 95
    p.x, p.y, p.prevX, p.prevY = x, y, x, y
    p.vx, p.vy = math.cos(angle) * speed, math.sin(angle) * speed - 65
    p.spin, p.angle = math.random() * 8 - 4, angle
    p.duration = 0.4 + math.random() * 0.75
    p.life = p.duration * (if warm then math.random() else 1)
    p.rgb = if math.random() < 0.28 then 0xFFE79E00 else 0x84E6FF00
end

-- 外观只在模拟步变化。高帧率下只需插值位置，复用上一轮的尺寸、旋转和颜色。
local function appearance(n, p)
    local alpha = p.life / p.duration
    buffer.writef64(sprites, n + 16, 1.5 + alpha * 3)
    buffer.writef64(sprites, n + 24, 1 + alpha)
    buffer.writef64(sprites, n + 32, p.angle)
    buffer.writef64(sprites, n + 40, p.rgb + math.floor(alpha * 172))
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
        for i = 1, COUNT do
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
