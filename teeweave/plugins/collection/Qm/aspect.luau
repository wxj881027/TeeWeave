-- id=qm.aspect
-- name=Qm 游戏宽高比
-- version=1.1.0
-- default=0
-- category=镜头
-- description=把地图、角色和几何辅助按选定比例映射到当前窗口。可用预设、百分比或精确分数。
-- usage=沿用 Qm 预设，合并 Best 自定分数和准星模式。分数超出 1 到 10 时取最接近的边界。只改变世界投影，不改 HUD、菜单、窗口大小和鼠标输入。极宽比例下视野高度会缩小。
-- parameters=世界宽高比、百分比、分子 (宽)、分母 (高)、准星移动距离、旁观时
-- tags=qm_aspect_preset
-- permissions=camera.control
-- required=camera.control

local o = weave.options
local cfg = {
    mode = o.choice("mode", "世界宽高比", 2, "5 比 4|4 比 3|3 比 2|16 比 9|21 比 9|百分比|自定分数"),
    ratio = o.slider("ratio", "百分比", 178, 100, 1000),
    numerator = o.slider("numerator", "分子 (宽)", 16, 1, 100000),
    denominator = o.slider("denominator", "分母 (高)", 9, 1, 100000),
    cursor = o.choice("cursor", "准星移动距离", 1, "随画面|保留原屏幕距离"),
    spec = o.choice("spec", "旁观时", 1, "继续使用|原版"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local presets={5/4,4/3,3/2,16/9,21/9}
weave.on("camera.update",function(_,_,_,spectating)
    if spectating and cfg.spec==2 then return end
    local ratio=presets[cfg.mode] or (if cfg.mode==6 then cfg.ratio/100 else cfg.numerator/cfg.denominator)
    weave.camera.aspect(math.clamp(ratio,1,10),cfg.cursor==2)
end)
