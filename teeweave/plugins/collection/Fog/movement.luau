-- id=fog.movement
-- name=Fog 扬尘、足印与风线
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=起跳、落地或急停时扬尘，跑步交替留下左右足印，高速移动时沿运动反方向拉出风线。
-- usage=三组效果仅跟随当前角色。脚下没有实心地面时不留足印。可分别调整触发速度、粒子、间距和配色。
-- parameters=开启起跳和急停扬尘、扬尘数量、起跳、落地、急停与换向、颗粒大小、不透明度 (%)、配色、开启足印、步距、保留时间 (毫秒)、足迹形状、开启高速风线、触发速度、风线数、长度上限、扩散半径
-- tags=fog_fun_dust fog_fun_footprints fog_fun_wind 动作尘土 逐渐融化的足迹 高速风切线 fog.dust fog.steps fog.wind
-- groups=dust_on|起跳和急停扬尘,steps_on|足印,wind_on|高速风线
-- conflicts=fog.dust,fog.steps,fog.wind
-- imports=fog.dust|dust|dust_dust,fog.dust|jump|dust_jump,fog.dust|land|dust_land,fog.dust|brake|dust_brake,fog.dust|size|dust_size,fog.dust|alpha|dust_alpha,fog.dust|color|dust_color,fog.steps|gap|steps_gap,fog.steps|life|steps_life,fog.steps|style|steps_style,fog.steps|alpha|steps_alpha,fog.steps|color|steps_color,fog.wind|threshold|wind_threshold,fog.wind|count|wind_count,fog.wind|reach|wind_reach,fog.wind|spread|wind_spread,fog.wind|alpha|wind_alpha,fog.wind|color|wind_color

local o = weave.options
local cfg = {
    dust_on = o.choice("dust_on", "开启起跳和急停扬尘", 1, "开|关"),
    dust_dust = o.slider("dust_dust", "扬尘数量", 12, 3, 32),
    dust_jump = o.choice("dust_jump", "起跳", 1, "开|关"),
    dust_land = o.choice("dust_land", "落地", 1, "开|关"),
    dust_brake = o.choice("dust_brake", "急停与换向", 1, "开|关"),
    dust_size = o.slider("dust_size", "颗粒大小", 8, 2, 20),
    dust_alpha = o.slider("dust_alpha", "不透明度 (%)", 80, 4, 100),
    dust_color = o.choice("dust_color", "配色", 6, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    steps_on = o.choice("steps_on", "开启足印", 1, "开|关"),
    steps_gap = o.slider("steps_gap", "步距", 34, 15, 80),
    steps_life = o.slider("steps_life", "保留时间 (毫秒)", 1700, 250, 8000),
    steps_style = o.choice("steps_style", "足迹形状", 1, "鞋印|爪印|水迹"),
    steps_alpha = o.slider("steps_alpha", "不透明度 (%)", 80, 4, 100),
    steps_color = o.choice("steps_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    wind_on = o.choice("wind_on", "开启高速风线", 1, "开|关"),
    wind_threshold = o.slider("wind_threshold", "触发速度", 11, 1, 64),
    wind_count = o.slider("wind_count", "风线数", 14, 3, 42),
    wind_reach = o.slider("wind_reach", "长度上限", 160, 24, 380),
    wind_spread = o.slider("wind_spread", "扩散半径", 52, 15, 140),
    wind_alpha = o.slider("wind_alpha", "不透明度 (%)", 80, 4, 100),
    wind_color = o.choice("wind_color", "配色", 6, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}

local dust, steps, wind = {}, {}, {}
local groups = {dust = dust, steps = steps, wind = wind}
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
    for _, p in ipairs(sparks) do
        local u = p.t / p.life
        local size = p.size * (0.4 + 1.7 * u)
        local alpha = math.floor(dust.alpha * math.min(1, 3 * (1 - u)) * 2.55)
        quad(p.x, p.y, size, size, p.rot, p.color + math.floor(alpha * 0.24 * (1 - u)))
    end
end
local function grounded(a)
    local x,y=a[2],a[3]+16
    return weave.map.solid(x-11,y) or weave.map.solid(x+11,y)
end
local vertices={}
local function paint()
    if #vertices>0 then weave.draw.mesh(vertices) table.clear(vertices) end
end
local function surface(x1,y1,c1,x2,y2,c2,x3,y3,c3,x4,y4,c4)
    local n=#vertices
    if n==6144 then paint() n=0 end
    vertices[n+1],vertices[n+2],vertices[n+3]=x1,y1,c1
    vertices[n+4],vertices[n+5],vertices[n+6]=x2,y2,c2
    vertices[n+7],vertices[n+8],vertices[n+9]=x3,y3,c3
    vertices[n+10],vertices[n+11],vertices[n+12]=x4,y4,c4
end
local function glow(x,y,rx,ry,c,alpha,n)
    local ax,ay=x+rx,y
    local middle=c+math.clamp(math.floor(alpha),0,255)
    for j=1,n do
        local t=j*6.283185307/n
        local bx,by=x+math.cos(t)*rx,y+math.sin(t)*ry
        surface(x,y,middle,ax,ay,c,bx,by,c,bx,by,c)
        ax,ay=bx,by
    end
end
local prints, last, left = {}, nil, false
local time, prev = 0, nil
local function reset()
    table.clear(prints)
    clearSparks()
    prev, last, left = nil, nil, false
end
weave.on("session.reset", reset)
weave.on("options.changed", function(key)
    if key == "dust_on" then prev = nil clearSparks() end
    if key == "steps_on" then last = nil table.clear(prints) end
end)
weave.on("frame", function(dt)
    time += math.max(0, dt)
    if dust.on == 1 then advance(dt) end
end)
local function footprint(a, ground)
    if not ground then last = nil return end
    if math.abs(a[4])<0.9 then return end
    if last and a[1]==last.id and math.abs(a[2]-last.x)<steps.gap and math.abs(a[3]-last.y)<32 then return end
    last={x=a[2],y=a[3],id=a[1]}
    local y=a[3]+14
    local dir=math.sign(a[4])
    if not weave.map.solid(a[2],y+2) then return end
    left=not left
    table.insert(prints,{a[2],y,dir,if left then 1 else -1,time})
    if #prints>128 then table.remove(prints,1) end
end
local function react(a, ground, t, swapped)
    if prev and prev.id==a[1] and not swapped and t>prev.t and t-prev.t<=6 and (a[2]-prev.x)^2+(a[3]-prev.y)^2<128^2 then
        local land=dust.land==1 and ground and not prev.floor and prev.vy>3
        local jump=dust.jump==1 and prev.floor and not ground and a[5]<-3
        local brake=dust.brake==1 and ground and math.abs(prev.vx)>5 and
            (a[4]*prev.vx<=0 or math.abs(a[4])<math.abs(prev.vx)*0.46 or a[7]*prev.vx<0 and prev.dir~=a[7])
        if land or jump or brake then
            local pressure=if land then math.min(2,prev.vy/8) else 0.9
            for i=1,dust.dust do
                local sign=if brake then math.sign(prev.vx) elseif i%2==0 then 1 else -1
                spawn(a[2]+sign*7,a[3]+11,sign*(14+math.random()*60)*pressure,-12-math.random()*46*pressure,
                    0.23+math.random()*0.28,dust.size*math.max(0.6,pressure),colors[dust.color],63,math.random()*3,2,4)
            end
        end
    end
    prev={id=a[1],floor=ground,vx=a[4],vy=a[5],t=t,x=a[2],y=a[3],dir=a[7]}
end
weave.on("tick", function(t, swapped)
    if dust.on ~= 1 and steps.on ~= 1 then return end
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] then prev, last = nil, nil return end
    local ground = grounded(a)
    if dust.on == 1 then react(a, ground, t, swapped) end
    if steps.on == 1 then footprint(a, ground) end
end)
local function streaks()
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local speed=math.sqrt(a[4]^2+a[5]^2)
    if speed<=wind.threshold then return end
    local gain=math.min(1,(speed-wind.threshold)/18)
    local dx,dy=a[4]/speed,a[5]/speed
    for i=1,wind.count do
        local phase=(i*0.672+time*(1.4+gain*1.2))%1
        local radius=(12+wind.spread*((i*0.321)%1))*(if i%2==0 then -1 else 1)
        local length=wind.reach*(0.12+0.88*gain)*(0.4+0.6*((i*0.729)%1))
        local offset=wind.reach*(0.38-phase)
        local x,y=a[2]+offset*dx+radius*dy,a[3]+offset*dy-radius*dx
        local tint=colors[wind.color]
        local c=tint+math.floor(math.sin(phase*math.pi)*wind.alpha*2.55*gain)
        surface(x-dy,y+dx,c,x+dy,y-dx,c,x-dx*length,y-dy*length,tint,x-dx*length,y-dy*length,tint)
    end
end
weave.on("world.before_players", function()
    if wind.on == 1 then streaks() end
    if dust.on == 1 then drawSparks() end
    paint()
    flush()
end)
weave.on("world.after_foreground",function()
    for i=#prints,1,-1 do
        local p=prints[i]
        local u=(time-p[5])*1000/steps.life
        if u>=1 then table.remove(prints,i) continue end
        local x,y,tint=p[1],p[2]+p[4],colors[steps.color]
        local alpha=math.floor(steps.alpha*2.55*(1-u^2))
        local c=tint+alpha
        if steps.style==3 then
            glow(x,y,10+u*6,4+u*2,tint,alpha,12)
        elseif steps.style==1 then
            quad(x+2*p[3],y,8,4-u*2,p[4]*0.08,c)
            quad(x-5*p[3],y,3,3-u,p[4]*0.08,c)
        else
            quad(x,y,4,4-u,0.785,c)
            for k=-1,1 do quad(x+4*p[3],y+k*2.5,1.7,1.7,0.785,c) end
        end
    end
    paint()
    flush()
end)
