-- id=qm.bounds
-- name=Qm 准星范围
-- version=1.0.0
-- default=0
-- permissions=game.pointer

-- 把游戏中的相对鼠标移动限制在画面矩形或正方形内。可缩小范围。
-- 操作 只在鼠标移动时生效，不影响菜单、系统光标或手柄。禁用后下次移动恢复原版限制。
local o = weave.options
local cfg = {
    shape = o.choice("shape", "边界", 1, "屏幕|正方形"),
    percent = o.slider("percent", "边界比例 (%)", 100, 10, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.pointer") then print("等待授权 game.pointer") return end

weave.on("control.pointer",function()
    local size=cfg.percent/100
    weave.control.limit(size,size,cfg.shape==2)
end)
