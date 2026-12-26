-- id=arghena.flourish
-- name=Arghena 蓄力转枪与连转
-- version=1.1.0
-- default=0
-- category=外观
-- description=长按开火让锤子或普通手枪逐渐加速旋转，也可以用独立动作键逐圈加速。松手后收尾。
-- usage=默认长按开火触发。使用连转动作键时，另授权按键并给「按住连转」绑定空闲键。喷气手枪不触发。
-- parameters=触发方式、开火蓄力 (ms)、峰值转速 (%)、加速时长 (ms)、连转初始周期 (ms)、最短周期 (ms)、连转周期系数 (%)、收尾持续 (ms)
-- tags=tc_hold_fire_weapon_spin
-- permissions=render.style,game.bind
-- required=render.style
-- actions=arghena.spin|按住连转

local o = weave.options
local cfg = {
    mode = o.choice("mode", "触发方式", 1, "长按开火|连转动作键|两种均可"),
    delay = o.slider("delay", "开火蓄力 (ms)", 1500, 200, 5000),
    speed = o.slider("speed", "峰值转速 (%)", 100, 50, 220),
    ramp = o.slider("ramp", "加速时长 (ms)", 10000, 2000, 20000),
    loop = o.slider("loop", "连转初始周期 (ms)", 1100, 300, 3000),
    min = o.slider("min", "最短周期 (ms)", 300, 100, 1500),
    step = o.slider("step", "连转周期系数 (%)", 68, 40, 95),
    endtime = o.slider("endtime", "收尾持续 (ms)", 560, 150, 2000),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local down,held,t,cycle,release,phase,slot,dt
local function reset()
    down,held,t,cycle,release,phase,slot,dt = false,false,0,cfg.loop,nil,0,-1,0
end
reset()
weave.on("session.reset",reset)
if weave.allowed("game.bind") then
    weave.on("game.binding_lost",reset)
    weave.on("game.binding",function(key,on) if key == "arghena.spin" then down = on end end)
end
weave.on("frame",function(delta) dt = math.clamp(delta*1000,0,80) end)
weave.on("render.players",function()
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] or (a[8] ~= 0 and (a[8] ~= 1 or bit32.band(a[17],128) ~= 0)) then reset() return end
    if slot ~= -1 and slot ~= a[1] then reset() end
    slot = a[1]
    local combo = down and cfg.mode ~= 1
    local firing = cfg.mode ~= 2 and weave.game.controls()[4] == 1
    if combo or firing then
        t += dt
        if combo or t >= cfg.delay then
            if not held then cycle,release = cfg.loop,nil end
            held = true
            local rate = if combo then 1/cycle else (0.5+math.clamp((t-cfg.delay)/cfg.ramp,0,1)*2.8)*cfg.speed/100000
            phase += rate*dt
            if phase >= 1 then
                phase %= 1
                if combo then cycle = math.max(cfg.min,cycle*cfg.step/100) end
            end
        end
    else
        t = 0
        if held then release = {elapsed=0,at=phase} held = false end
    end
    if release then
        release.elapsed += dt
        local s = math.min(1,release.elapsed/cfg.endtime)
        phase = release.at+(2-release.at)*(1-(1-s)^2)
        if s >= 1 then phase,release = 0,nil end
    end
    if held or release then
        local turn = phase*math.pi*2
        weave.render.set(a[1],"rotation",turn*(if math.cos(a[6]) > 0 then 1 else -1))
        weave.render.set(a[1],"weapon_y",-8*math.sin(turn))
    end
end)
