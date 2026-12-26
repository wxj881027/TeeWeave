-- id=example.practice-feedback
-- name=练习存点星芒
-- version=1.0.0
-- default=0
-- author=TeeWeave
-- category=世界特效
-- description=在本地练习中手动存点成功时，从视野中心散开一圈星芒，四个存点槽各有自己的颜色。
-- usage=先启用 Qm 本地练习，打开「公开练习状态和手动存点通知」，绑定进入练习和存点按键。进入练习后手动存点即可看到星芒。此插件不读取轨迹，也不能控制角色。
-- parameters=持续时间（毫秒）
-- tags=示例 依赖 事件 服务 存点
-- requires=qm.practice

local duration = weave.options.slider("duration", "持续时间（毫秒）", 520, 200, 1500)
local colors = {0x6BFAD000, 0xFFB65F00, 0xA994FF00, 0xFF7C9800}
local batch = {}
local slot, age = nil, 0

weave.on("options.changed", function(_, value) duration = value end)
weave.on("session.reset", function() slot = nil end)

-- 提供者发通知时还在执行自己的回调。记录槽号，等下一帧再查它的公开状态。
weave.on("qm.practice.saved", function(index)
    if colors[index] then slot, age = index, 0 end
end)
weave.on("frame", function(dt)
    if not slot then return end
    age += 1000 * dt
    if age >= duration or weave.qm.practice.status() ~= 1 then slot = nil end
end)
weave.on("world.after_foreground", function()
    if not slot then return end
    local bounds = weave.world.bounds()
    if #bounds < 4 then return end
    local cx, cy = (bounds[1] + bounds[3]) / 2, (bounds[2] + bounds[4]) / 2
    local t = age / duration
    local radius = (bounds[4] - bounds[2]) * (0.05 + 0.09 * (1 - (1 - t)^3))
    local color = colors[slot] + math.floor(245 * (1 - t)^2)
    table.clear(batch)
    for i = 0, 15 do
        local a = i * math.pi / 8 + t * 0.18
        local r = radius * (if i % 2 == 0 then 1 else 0.83)
        local n = #batch
        batch[n + 1], batch[n + 2] = cx + r * math.cos(a), cy + r * math.sin(a)
        batch[n + 3], batch[n + 4] = 4 + 14 * (1 - t), 3
        batch[n + 5], batch[n + 6] = a, color
    end
    weave.draw.sprites(batch)
end)
