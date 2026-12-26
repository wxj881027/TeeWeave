-- id=entity.physics-balls
-- name=Entity 物理球
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=本地模拟会反弹、相撞、受角色推动的球。地图死亡格可清除球，不改变玩家物理。
-- usage=默认生成三颗球，变更数量后重新生成。若要按键加球或清空，另授予按键权限并绑定相应动作。
-- parameters=初始数量、半径、弹性 (%)、重力 (%)、角色推力 (%)、死亡格、外观、配色
-- tags=ec_physic_balls_kill_border
-- permissions=game.bind
-- actions=entity.ball|加一颗球,entity.clear|清空球
-- groups=count|物理模拟,skin|球体外观

local o = weave.options
local cfg = {
    count = o.slider("count", "初始数量", 3, 0, 16),
    radius = o.slider("radius", "半径", 13, 4, 22),
    bounce = o.slider("bounce", "弹性 (%)", 66, 0, 100),
    gravity = o.slider("gravity", "重力 (%)", 100, 0, 240),
    push = o.slider("push", "角色推力 (%)", 120, 0, 300),
    kill = o.choice("kill", "死亡格", 1, "清除|穿过"),
    skin = o.choice("skin", "外观", 1, "双色球|角色外观"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

local balls, accumulator, spawned = {}, 0, false
local function reset()
    table.clear(balls)
    accumulator, spawned = 0, false
end
weave.on("session.reset", reset)
local function add(p)
    if #balls == 16 then table.remove(balls, 1) end
    local dir = p[6] + (#balls % 5 - 2) * 0.3
    local x, y = p[2] + math.cos(dir) * 32, p[3] - 12 + math.sin(dir) * 26
    if weave.map.solid(x, y) then x, y = p[2], p[3] end
    table.insert(balls, {x, y, math.cos(dir) * 240, -180 + 140 * math.sin(dir)})
end
if weave.allowed("game.bind") then
    weave.on("game.binding", function(action, pressed)
        if not pressed then return end
        if action == "entity.clear" then table.clear(balls) return end
        local p = weave.world.actor(weave.game.local_id())
        if p[1] and action == "entity.ball" then add(p) end
    end)
end
local function contact(b, px, py, pvx, pvy, radius, weight)
    local dx, dy = b[1] - px, b[2] - py
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist >= radius then return 0, 0 end
    local nx, ny = if dist > 0.001 then dx / dist else 0, if dist > 0.001 then dy / dist else -1
    local correction = (radius - dist) * weight
    b[1] += nx * correction
    b[2] += ny * correction
    local j = math.max(0, -(nx * (b[3] - pvx) + ny * (b[4] - pvy))) * (1 + cfg.bounce / 100) * weight
    b[3] += nx * j
    b[4] += ny * j
    return nx * j, ny * j
end
local function step(dt, players)
    local r, bounce = cfg.radius, cfg.bounce * 0.01
    for i = #balls, 1, -1 do
        local b = balls[i]
        b[4] += 1120 * cfg.gravity * 0.01 * dt
        local x, y = b[1], b[2]
        local nx = x + math.clamp(b[3], -800, 800) * dt
        if weave.map.solid(nx + math.sign(b[3]) * r, y) then b[3] *= -bounce else b[1] = nx end
        local ny = y + math.clamp(b[4], -800, 800) * dt
        if weave.map.solid(b[1], ny + math.sign(b[4]) * r) then
            b[4] = if math.abs(b[4]) < 24 then 0 else -b[4] * bounce
            b[3] *= 0.97
        else b[2] = ny end
        for k = 1, #players, 18 do
            contact(b, players[k + 1], players[k + 2], players[k + 3] * cfg.push / 2, players[k + 4] * cfg.push / 2, r + 14, 1)
        end
        for j = 1, i - 1 do
            local other = balls[j]
            local jx, jy = contact(b, other[1], other[2], other[3], other[4], r * 2, 0.5)
            other[3] -= jx
            other[4] -= jy
        end
        if weave.map.solid(b[1], b[2]) then b[1], b[2] = x, y end
        local tile = weave.map.tile(b[1], b[2])
        if (cfg.kill == 1 and (tile[1] == 2 or tile[3] == 2)) or math.abs(b[1]) + math.abs(b[2]) > 2e6 then table.remove(balls, i) end
    end
end
weave.on("frame", function(dt)
    if not spawned then
        local p = weave.world.actor(weave.game.local_id())
        if not p[1] then return end
        for _ = 1, cfg.count do add(p) end
        spawned = true
    end
    accumulator = math.min(accumulator + math.max(dt, 0), 0.05)
    if accumulator < 1 / 120 then return end
    local players = weave.world.actors()
    while accumulator >= 1 / 120 do step(1 / 120, players) accumulator -= 1 / 120 end
end)
weave.on("options.changed", function(key) if key == "count" then reset() end end)
weave.on("world.after_players", function()
    local r = cfg.radius
    for _, b in ipairs(balls) do
        local x, y = b[1], b[2]
        if cfg.skin == 2 and weave.draw.tee(weave.game.local_id(), x, y, r * 3.8, b[3], b[4], 4, 1) then continue end
        weave.draw.rect(x - r, y - r, 2 * r, 2 * r, 0x172D4DFF, r)
        weave.draw.rect(x - r + 1.5, y - r + 1.5, 2 * r - 3, 2 * r - 3, colors[cfg.color] + 245, r)
        weave.draw.rect(x - r * 0.6, y - r * 0.65, 0.53 * r, 0.43 * r, 0xFFFFFFBB, r)
    end
end)
