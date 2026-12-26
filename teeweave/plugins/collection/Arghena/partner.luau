-- id=arghena.partner
-- name=Arghena 分身独立操作
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=用独立按键控制未选中的角色移动、跳跃、开火和出钩。可按动作选择同步，也可以锁定瞄准方向。
-- usage=连好分身，给需要的动作分别绑定空闲键。原版复制动作、分身控制、持续上锤和本地练习优先。
-- parameters=左右同步、跳跃同步、出钩同步、开火同步、瞄准模式、切换角色
-- tags=cl_dummy_control_move
-- permissions=game.input,game.partner,game.bind
-- required=game.input,game.partner,game.bind
-- actions=arghena.left|分身向左,arghena.right|分身向右,arghena.jump|分身跳跃,arghena.hook|分身出钩,arghena.fire|分身开火,arghena.lock|锁定瞄准

local o = weave.options
local cfg = {
    direction = o.choice("direction", "左右同步", 1, "独立|同步|镜像"),
    jump = o.choice("jump", "跳跃同步", 1, "独立|同步"),
    hook = o.choice("hook", "出钩同步", 1, "独立|同步"),
    fire = o.choice("fire", "开火同步", 1, "独立|同步"),
    aim = o.choice("aim", "瞄准模式", 1, "动作时跟随|持续跟随|锁定|保持原方向"),
    flip = o.choice("flip", "切换角色", 1, "清空按键|继续按住"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.partner") then print("等待授权 game.partner") return end

local held,slot,ax,ay = {},nil,nil,nil
local accepted = {["arghena.left"]=true,["arghena.right"]=true,["arghena.jump"]=true,["arghena.hook"]=true,["arghena.fire"]=true}
local function reset() table.clear(held) slot,ax,ay = nil,nil,nil end
weave.on("control.lost",reset)
weave.on("game.binding_lost",reset)
weave.on("session.reset",reset)
weave.on("game.binding",function(key,down)
    if key == "arghena.lock" and down then
        if ax then ax,ay = nil,nil
        else
            local q = weave.game.controls()
            if q[5] then ax,ay = q[5],q[6] end
        end
    elseif accepted[key] then held[key] = down end
end)
weave.on("control.sample",function(s)
    local c = weave.world.clock()
    if not c[5] or c[5] < 0 then reset() return end
    if slot and s[1] ~= slot and cfg.flip == 1 then reset() end
    slot = s[1]
    local l,r = held["arghena.left"],held["arghena.right"]
    local dir = if l or r then (if l and r then 0 elseif l then -1 else 1)
        elseif cfg.direction == 2 then s[4] elseif cfg.direction == 3 then -s[4] else -2
    local jump = if held["arghena.jump"] then 1 elseif cfg.jump == 2 then s[5] else -1
    local hook = if held["arghena.hook"] then 1 elseif cfg.hook == 2 then s[6] else -1
    local fire = held["arghena.fire"] == true or cfg.fire == 2 and s[7] == 1
    local x,y = 0,0
    if ax then x,y = ax,ay
    elseif cfg.aim == 3 then ax,ay = s[8],s[9] x,y = ax,ay
    elseif cfg.aim == 2 or cfg.aim == 1 and (hook == 1 or fire) then x,y = s[8],s[9] end
    if dir == -2 and jump == -1 and hook == -1 and not fire and x == 0 and y == 0 then return end
    weave.control.partner(dir,jump,hook,fire,math.clamp(x,-4096,4096),math.clamp(y,-4096,4096))
end)
