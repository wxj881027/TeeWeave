-- id=qm.deepfly
-- name=Qm 分身上锤
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=DF 跟随受控角色开火，HDF 单独按键触发分身锤，不写入原有绑定。
-- usage=连好分身，默认跟随开火。HDF 模式需另授权按键并给「按住触发 HDF」绑定空闲键。关闭原版持续上锤可避免一直生效。
-- parameters=触发
-- tags=qm_deepfly_mode
-- permissions=game.input,game.dummy,game.bind
-- required=game.input,game.dummy
-- actions=qm.hammer|按住触发 HDF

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
if weave.allowed("game.bind") then
    weave.on("game.binding_lost", reset)
    weave.on("game.binding", function(name, down)
        if name == "qm.hammer" then held = down end
    end)
end
weave.on("control.sample", function(s)
    if (cfg.mode ~= 2 and s[7] == 1) or (cfg.mode ~= 1 and held) then weave.control.hammer() end
end)
