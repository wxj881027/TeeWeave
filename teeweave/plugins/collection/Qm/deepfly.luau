-- id=qm.deepfly
-- name=Qm 分身上锤
-- version=1.0.0
-- default=0
-- permissions=game.input,game.dummy

-- DF 跟随受控角色开火，HDF 单独按键触发分身锤，不写入原有绑定。
-- 操作 连接分身。HDF 请给空闲键绑定 +tw_action qm.hammer。关闭原版持续上锤可避免一直生效。
local o = weave.options
local cfg = {
    mode = o.choice("mode", "触发", 1, "DF 跟随开火|HDF 单独按键|两者均可"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.dummy") then print("等待授权 game.dummy") return end

local held = false
local function reset() held = false end
weave.on("session.reset", reset)
weave.on("control.lost", reset)
weave.on("game.action", function(name, down)
    if name == "qm.hammer" then held = down end
end)
weave.on("control.sample", function(s)
    if (cfg.mode ~= 2 and s[7] == 1) or (cfg.mode ~= 1 and held) then weave.control.hammer() end
end)
