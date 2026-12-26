-- id=entity.sensitivity
-- name=Entity 横纵灵敏度
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=分开调整游戏内横向、纵向鼠标倍率。支持为本体和分身设置不同倍率。
-- usage=原有灵敏度乘以设定的百分比。只影响游戏鼠标，不改菜单、手柄或系统速度。
-- parameters=横向倍率 (%)、纵向倍率 (%)、独立设置分身、分身横向倍率 (%)、分身纵向倍率 (%)
-- tags=ec_decouple_mouse_sens
-- permissions=game.pointer
-- required=game.pointer

local o = weave.options
local cfg = {
    x = o.slider("x", "横向倍率 (%)", 100, 5, 800),
    y = o.slider("y", "纵向倍率 (%)", 75, 5, 800),
    separate = o.choice("separate", "独立设置分身", 2, "开|关"),
    dx = o.slider("dx", "分身横向倍率 (%)", 100, 5, 800),
    dy = o.slider("dy", "分身纵向倍率 (%)", 100, 5, 800),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.pointer") then print("等待授权 game.pointer") return end

weave.on("control.pointer",function(conn)
    local other=conn==1 and cfg.separate==1
    local x=other and cfg.dx or cfg.x
    local y=other and cfg.dy or cfg.y
    if x~=100 or y~=100 then weave.control.sensitivity(x/100,y/100) end
end)
