-- id=mini.view
-- name=分身小窗
-- version=1.1.0
-- author=TeeWeave
-- category=镜头
-- description=通过圆角小窗查看另一个角色周围的地图和玩家。
-- usage=连接分身并等待两个角色出生。调整停靠位置和画面放大，切换控制角色时小窗同步交换视角。
-- parameters=窗口大小、画面放大、停靠位置、水平边距、垂直边距、圆角、边框细线
-- tags=分身 小窗 画中画 缩放

-- 位置和大小使用高度为 300 的 HUD 坐标。放大倍率只改变窗内视野。
local o = weave.options
local settings = {
    size = o.slider("size", "窗口大小 (%)", 100, 50, 180),
    zoom = o.slider("zoom", "画面放大 (%)", 155, 50, 300),
    corner = o.choice("corner", "停靠位置", 1, "右上|左上|右下|左下"),
    gap_x = o.slider("gap_x", "水平边距", 16, 0, 300),
    gap_y = o.slider("gap_y", "垂直边距", 10, 0, 260),
    rounding = o.slider("rounding", "圆角 (%)", 11, 0, 20),
    rim = o.choice("rim", "边框细线", 1, "跟随角色|纯黑|湖蓝|琥珀"),
}

weave.on("options.changed", function(key, value)
    settings[key] = value
end)

weave.on("hud.draw", function(width, height)
    local active = weave.game.connection()
    if active < 0 then return end
    local other = 1 - active
    local h = math.min(68 * settings.size / 100, height, width * 9 / 16)
    if h < 16 then return end
    local w = h * 16 / 9
    local x = math.min(settings.gap_x, width - w)
    local y = math.min(settings.gap_y, height - h)
    if settings.corner == 1 or settings.corner == 3 then x = width - w - x end
    if settings.corner > 2 then y = height - h - y end
    local color = if other == 1 then 0x34445EFF else 0x5D432CFF
    if settings.rim == 2 then color = 0x07080AFF
    elseif settings.rim == 3 then color = 0x509EBFFF
    elseif settings.rim == 4 then color = 0xE9B762FF end

    -- -1 指定这条连接自己的角色。未连接、等待出生或缺少快照时不会画出空框。
    weave.draw.scene(other, -1, x, y, w, h, settings.zoom / 100, h * settings.rounding / 100, color)
end)
