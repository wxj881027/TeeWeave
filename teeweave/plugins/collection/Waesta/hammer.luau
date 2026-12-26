-- id=waesta.hammer
-- name=Waesta 近身锤击
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按住时，对当前朝向可锤到的队友请求锤击。默认只对冻结角色生效，可选自动朝向。
-- usage=给「按住近身锤击」绑定空闲键。需手持锤。默认保留手动方向，开启转向目标会改变本次瞄准输入。
-- parameters=目标角色、瞄准方式、挥锤间隔 (Tick)、中心距离上限
-- tags=wc_auto_hammer
-- permissions=game.input,game.fire,game.control,game.bind
-- required=game.input,game.fire,game.control,game.bind
-- actions=waesta.hammer|按住近身锤击

local o = weave.options
local cfg = {
    scope = o.choice("scope", "目标角色", 1, "仅冻结|全部同队|仅另一角色"),
    face = o.choice("face", "瞄准方式", 1, "沿用当前|转向目标"),
    delay = o.slider("delay", "挥锤间隔 (Tick)", 17, 6, 50),
    range = o.slider("range", "中心距离上限", 60, 24, 63),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.fire") then print("等待授权 game.fire") return end
if not weave.allowed("game.control") then print("等待授权 game.control") return end

local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local held = false
local function release() held = false end
weave.on("control.lost",release)
weave.on("game.binding_lost",release)
weave.on("session.reset",release)
weave.on("game.binding",function(key,down)
    if key == "waesta.hammer" then held = down end
end)

local last
weave.on("control.sample",function(s)
    if not held or s[7] == 1 or last and s[12] >= last and s[12]-last < cfg.delay then return end
    local c = weave.world.clock()
    local me = weave.world.actor(weave.game.local_id())
    if me[8] ~= 0 or frozen(me,1,c[1]) or bit32.band(me[17],4) ~= 0 then return end
    local mag = math.max(1,math.sqrt(s[8]^2+s[9]^2))
    local hx,hy = 21*s[8]/mag,21*s[9]/mag
    local a = weave.world.actors()
    local best,tx,ty
    for i = 1,#a,18 do
        if a[i] == me[1] or a[i+14] ~= me[15] or bit32.band(a[i+16],4) ~= 0 then continue end
        if cfg.scope == 1 and not frozen(a,i,c[1]) or cfg.scope == 3 and a[i] ~= c[5-c[6]] then continue end
        local dx,dy = a[i+1]-me[2],a[i+2]-me[3]
        local dist = dx*dx+dy*dy
        if dist < 1 or dist > cfg.range^2 or best and dist >= best then continue end
        if cfg.face == 1 and (dx-hx)^2+(dy-hy)^2 > 42^2 then continue end
        local ray = weave.map.trace(me[2],me[3],a[i+1],a[i+2],0)
        if ray[1] == 0 then best,tx,ty = dist,dx,dy end
    end
    if best then
        if cfg.face == 2 and not weave.control.aim(tx,ty) then return end
        if weave.control.fire() then last = s[12] end
    end
end)
