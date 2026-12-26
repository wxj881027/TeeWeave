-- id=just.impact
-- name=Just 冲击波与震动
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=锤击、爆炸或高速撞墙时画出扩散的冲击波和余烬，附近撞击可以带动镜头短暂震动。
-- usage=冲击波和镜头分别设置触发来源。镜头震动默认关闭，开启前需授权镜头控制。距离越远震动越轻，旁观时不震动。
-- parameters=开启冲击波、锤击、爆炸、自己撞墙、冲击波大小 (%)、余烬数量、不透明度 (%)、配色、开启镜头震动、撞墙、强度 (%)、影响距离、衰减 (毫秒)
-- tags=jc_shockwave_fx jc_micro_shake 冲击波 撞击镜头反馈 just.shock just.shake
-- permissions=camera.control
-- groups=wave_on|冲击波,shake_on|镜头震动
-- needs=shake_on|camera.control,shake_explosion|camera.control,shake_hammer|camera.control,shake_wall|camera.control,shake_power|camera.control,shake_radius|camera.control,shake_length|camera.control
-- conflicts=just.shock,just.shake
-- imports=just.shock|hammer|wave_hammer,just.shock|explosion|wave_explosion,just.shock|wall|wave_wall,just.shock|power|wave_power,just.shock|embers|wave_embers,just.shock|alpha|wave_alpha,just.shock|color|wave_color,just.shake|explosion|shake_explosion,just.shake|hammer|shake_hammer,just.shake|wall|shake_wall,just.shake|power|shake_power,just.shake|radius|shake_radius,just.shake|length|shake_length

local o = weave.options
local cfg = {
    wave_on = o.choice("wave_on", "开启冲击波", 1, "开|关"),
    wave_hammer = o.choice("wave_hammer", "锤击", 1, "开|关"),
    wave_explosion = o.choice("wave_explosion", "爆炸", 1, "开|关"),
    wave_wall = o.choice("wave_wall", "自己撞墙", 1, "开|关"),
    wave_power = o.slider("wave_power", "冲击波大小 (%)", 100, 20, 200),
    wave_embers = o.slider("wave_embers", "余烬数量", 12, 0, 36),
    wave_alpha = o.slider("wave_alpha", "不透明度 (%)", 80, 4, 100),
    wave_color = o.choice("wave_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    shake_on = o.choice("shake_on", "开启镜头震动", 2, "开|关"),
    shake_explosion = o.choice("shake_explosion", "爆炸", 1, "开|关"),
    shake_hammer = o.choice("shake_hammer", "锤击", 1, "开|关"),
    shake_wall = o.choice("shake_wall", "撞墙", 1, "开|关"),
    shake_power = o.slider("shake_power", "强度 (%)", 60, 1, 200),
    shake_radius = o.slider("shake_radius", "影响距离", 570, 80, 1800),
    shake_length = o.slider("shake_length", "衰减 (毫秒)", 280, 60, 600),
}

local wave, shake = {}, {}
local groups = {wave = wave, shake = shake}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)

local d = weave.draw
local batch = {}
local function flush()
    if #batch > 0 then d.sprites(batch) table.clear(batch) end
end
local function quad(x, y, w, h, angle, rgba)
    local n = #batch
    if n == 6144 then flush() n = 0 end
    batch[n + 1], batch[n + 2], batch[n + 3] = x, y, w
    batch[n + 4], batch[n + 5], batch[n + 6] = h, angle, rgba
end
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local function ring(x, y, r, size, color, n)
    local ax, ay = x + r, y
    for i = 1, n do
        local t = i * 6.2831853 / n
        local bx, by = x + math.cos(t) * r, y + math.sin(t) * r
        stroke(ax, ay, bx, by, size, color)
        ax, ay = bx, by
    end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
-- 到期时与末尾互换，不在逐帧循环中移动整条队列。
local sparks={}
local function spawn(x,y,vx,vy,life,size,color,gravity,angle,spin,style)
    if #sparks>=384 then return end
    sparks[#sparks+1]={x=x,y=y,vx=vx,vy=vy,life=life,t=0,size=size,color=color,g=gravity,
        rot=angle or 0,spin=spin or 0,style=style or 1}
end
local function clearSparks() table.clear(sparks) end
local function advance(dt)
    dt=math.max(0,dt)
    for i=#sparks,1,-1 do
        local p=sparks[i]
        p.t+=dt
        if p.t>=p.life then
            sparks[i]=sparks[#sparks]
            sparks[#sparks]=nil
        else
            p.x+=p.vx*dt
            p.y+=p.vy*dt+0.5*p.g*dt*dt
            p.vy+=p.g*dt
            p.rot+=p.spin*dt
        end
    end
end
local function drawSparks()
    for _,p in ipairs(sparks) do
        local u=p.t/p.life
        local pulse=math.min(1,3*(1-u))
        local radius=p.size*(1-u*0.63)
        local alpha=math.floor(wave.alpha*pulse*2.55)
        if p.style==2 then
            quad(p.x,p.y,radius*3.2,radius*0.52,p.rot,p.color+alpha)
        elseif p.style==3 then
            local angle=math.atan2(p.vy,p.vx)
            quad(p.x,p.y,radius*5,radius*1.8,angle,p.color+math.floor(alpha*0.16))
            quad(p.x,p.y,radius*3.4,radius*0.62,angle,p.color+alpha)
        elseif p.style==4 then
            local size=p.size*(0.4+1.7*u)
            quad(p.x,p.y,size,size,p.rot,p.color+math.floor(alpha*0.24*(1-u)))
        else
            quad(p.x,p.y,radius,radius,p.rot,p.color+alpha)
        end
    end
end

local shock,last,prev={},nil,nil
local function hit(x,y,r,color)
    if #shock>=14 then return end
    table.insert(shock,{x,y,0,r*wave.power/100,color})
    for j=1,wave.embers do
        local a=math.random()*math.pi*2
        local v=r*(0.55+math.random()*1.3)
        spawn(x,y,math.cos(a)*v,math.sin(a)*v-80,0.4+math.random()*0.43,3,color,400,0,0,3)
    end
end
local time, force, phase = 0, 0, 0
local camera = weave.allowed("camera.control")
local function impulse(strength)
    force = math.min(12, force + strength)
    time = 0
end
weave.on("tick", function(t, swap)
    local visual, motion = wave.on == 1, camera and shake.on == 1
    if t == last or not (visual or motion) then return end
    last = t
    local a = weave.world.actor(weave.game.local_id())
    local e = weave.world.objects(4)
    for i = 1, #e, 4 do
        if visual then
            if e[i] == 1 and wave.hammer == 1 then hit(e[i + 1], e[i + 2], 62, colors[wave.color])
            elseif e[i] == 2 and wave.explosion == 1 then hit(e[i + 1], e[i + 2], 164, 0xFFB05800) end
        end
        if motion and a[1] then
            local strength = if shake.explosion == 1 and e[i] == 2 then 8 elseif shake.hammer == 1 and e[i] == 1 then 2.8 else 0
            local distance = math.sqrt((e[i + 1] - a[2])^2 + (e[i + 2] - a[3])^2)
            if distance < shake.radius and strength > 0 then impulse((1 - distance / shake.radius)^2 * strength) end
        end
    end
    if not swap and a[1] and prev and a[1] == prev[1] then
        local wall = false
        for axis = 1, 2 do
            local v = prev[3 + axis]
            if math.abs(v) <= 9 or math.abs(a[3 + axis]) >= 2 then continue end
            local x = a[2] + (if axis == 1 then math.sign(v) * 17 else 0)
            local y = a[3] + (if axis == 2 then math.sign(v) * 17 else 0)
            if weave.map.solid(x, y) then
                if visual and wave.wall == 1 then hit(x, y, math.min(120, 50 + math.abs(v)*2), colors[wave.color]) end
                if math.abs(v) > 9 + axis and math.abs(a[3 + axis]) < 1 then wall = true end
            end
        end
        if motion and shake.wall == 1 and wall then impulse(4.5) end
    end
    prev = a
end)
weave.on("options.changed", function(key)
    if key == "wave_on" then clearSparks() table.clear(shock) end
    if key == "shake_on" then force = 0 end
end)
weave.on("session.reset", function()
    clearSparks()
    table.clear(shock)
    prev, last, time, force, phase = nil, nil, 0, 0, 0
end)
if camera then
    weave.on("camera.update",function(_,_,_,spectate,dt)
        if shake.on ~= 1 then return end
        time+=dt
        phase=(phase+dt*101)%628.3185
        if time*1000>=shake.length then force=0 return end
        if force<=0 or spectate then return end
        local amplitude=force*(1-time*1000/shake.length)^2*shake.power/100
        weave.camera.pan(math.sin(phase)*amplitude,math.cos(phase*1.33)*amplitude)
    end)
end
weave.on("frame",function(dt)
    advance(dt)
    for i=#shock,1,-1 do
        shock[i][3]+=dt/0.48
        if shock[i][3]>=1 then table.remove(shock,i) end
    end
end)
weave.on("world.after_foreground",function()
    for _,s in ipairs(shock) do
        local r=s[4]*(1-(1-s[3])^3)
        local k=(1-s[3])^2*wave.alpha
        ring(s[1],s[2],r,7,s[5]+math.floor(k*0.62),32)
        ring(s[1],s[2],r,2,s[5]+math.floor(k*2.5),32)
    end
    drawSparks()
    flush()
end)
