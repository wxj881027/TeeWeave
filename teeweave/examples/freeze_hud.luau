-- id=freeze.hud
-- name=掉水计数 HUD
-- requires=freeze.stats

-- UI 不维护统计状态。当前控制的角色暂时没有可信样本时隐藏计数。
weave.on("hud.draw", function(width, height)
    local stats = weave.freeze.stats.current()
    if #stats == 0 then return end
    local label = string.format("掉水 %d 次", stats[1])
    local size = weave.draw.measure(8, label)
    local x, y = 12, 48
    weave.draw.rect(x - 5, y - 3, size[1] + 10, size[2] + 6, 0x101C2ADD, 3)
    weave.draw.text(x, y, 8, label, if stats[2] == 1 then 0x80DBFFFF else 0xFFFFFFFF)
end)
