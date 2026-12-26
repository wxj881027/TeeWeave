-- id=freeze.hud
-- name=掉水计数 HUD
-- version=1.1.0
-- author=TeeWeave
-- category=练习与保护
-- description=在画面上显示当前控制角色的掉水次数。
-- usage=先启用「掉水计数服务」，再按需要调整显示样式。切换分身会切换统计对象。
-- parameters=字号、距左侧、距顶部、背景不透明度、冻结时文字颜色
-- tags=冻结 掉水 HUD
-- requires=freeze.stats

local o = weave.options
local settings = {
    size = o.slider("size", "字号", 8, 5, 24),
    left = o.slider("left", "距左侧", 12, 5, 500),
    top = o.slider("top", "距顶部", 48, 3, 280),
    opacity = o.slider("opacity", "背景不透明度 (%)", 87, 0, 100),
    theme = o.choice("theme", "冻结时文字颜色", 1, "冰蓝|薄荷|琥珀|白色"),
}
local colors = {0x80DBFFFF, 0x8AFFC1FF, 0xFFCA78FF, 0xFFFFFFFF}

weave.on("options.changed", function(key, value)
    settings[key] = value
end)

-- 调整样式不重载计数服务。当前角色暂时没有可信样本时隐藏计数。
weave.on("hud.draw", function(width, height)
    local stats = weave.freeze.stats.current()
    if #stats == 0 then return end
    local label = string.format("掉水 %d 次", stats[1])
    local bounds = weave.draw.measure(settings.size, label)
    local x = math.clamp(settings.left, 5, math.max(5, width - bounds[1] - 5))
    local y = math.clamp(settings.top, 3, math.max(3, height - bounds[2] - 3))
    local bg = 0x101C2A00 + math.round(settings.opacity * 2.55)
    weave.draw.rect(x - 5, y - 3, bounds[1] + 10, bounds[2] + 6, bg, 3)
    weave.draw.text(x, y, settings.size, label, if stats[2] == 1 then colors[settings.theme] else 0xFFFFFFFF)
end)
