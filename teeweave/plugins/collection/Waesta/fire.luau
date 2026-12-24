-- id=waesta.fire
-- name=Waesta 按住连发
-- version=1.0.0
-- default=0
-- permissions=game.input,game.fire

-- 按住自定义动作键持续开火，或按设定的 Tick 间隔重复按下。松开、换图或失焦停止。
-- 操作 绑定 +tw_action waesta.fire。默认仅保持按下，手枪等非自动武器需要定时连按。原版装填时间不变。
local o = weave.options
local cfg = {
    mode = o.choice("mode", "触发方式", 1, "保持按下|定时连按"),
    interval = o.slider("interval", "连按间隔 (Tick)", 7, 2, 60),
    weapon = o.choice("weapon", "限制武器", 1, "不限|锤|手枪|霰弹枪|榴弹|激光"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.fire") then print("等待授权 game.fire") return end

local held = false
local function release() held = false end
weave.on("control.lost",release)
weave.on("session.reset",release)
weave.on("game.action",function(key,down)
    if key == "waesta.fire" then held = down end
end)

local tick
weave.on("control.sample",function(s)
    if not held or s[7] == 1 then tick = nil return end
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] or cfg.weapon ~= 1 and a[8] ~= cfg.weapon-2 then tick = nil return end
    if not tick or tick > s[12] then tick = s[12] end
    if cfg.mode == 1 or (s[12]-tick)%cfg.interval == 0 then weave.control.fire() end
end)
