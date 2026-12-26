-- id=waesta.rehook
-- name=Waesta 持续重钩
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按住动作键并持续按钩，在钩索自动断开后短暂松钩，随后重试原方向或附近可钩墙面。
-- usage=给「按住重钩」绑定空闲键。重试时仍需玩家按住原版钩键。
-- parameters=重试方向、左右扫描角度、重试间隔 (Tick)
-- tags=wc_auto_rehook
-- permissions=game.input,game.control,game.bind
-- required=game.input,game.control,game.bind
-- actions=waesta.rehook|按住重钩

local o = weave.options
local cfg = {
    mode = o.choice("mode", "重试方向", 1, "维持原方向|邻近墙面"),
    range = o.slider("range", "左右扫描角度", 35, 5, 100),
    wait = o.slider("wait", "重试间隔 (Tick)", 4, 2, 30),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.control") then print("等待授权 game.control") return end

local held = false
local function release() held = false end
weave.on("control.lost",release)
weave.on("game.binding_lost",release)
weave.on("session.reset",release)
weave.on("game.binding",function(key,down)
    if key == "waesta.rehook" then held = down end
end)

local last,releaseAt
local function aimForWall(a,angle)
    local length = math.clamp(weave.world.tuning()[2] or 0,0,8192)
    for step = 0,10 do
        for sign = -1,1,2 do
            local t = angle+sign*math.rad(cfg.range)*step/10
            local x,y = math.cos(t),math.sin(t)
            local ray = weave.map.trace(a[2],a[3],a[2]+x*length,a[3]+y*length,1)
            if ray[1] == 1 and ray[6] == 0 then return weave.control.aim(400*x,400*y) end
        end
    end
end
weave.on("control.sample",function(s)
    if not held or s[6] == 0 then last,releaseAt = nil,nil return end
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    if last and s[12] < last then last,releaseAt = nil,nil end
    if a[11] == -1 and (not last or s[12]-last >= cfg.wait) then
        last,releaseAt = s[12],s[12]
    end
    if releaseAt == s[12] then weave.control.hook(false)
    elseif releaseAt and s[12] == releaseAt+1 and cfg.mode == 2 then aimForWall(a,math.atan2(s[9],s[8])) end
end)
