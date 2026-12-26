-- id=fog.particles
-- name=Fog 角色事件粒子
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=冻结时长出冰棱，解冻时滴水。钩索命中产生火花，死亡时扬起余烬，终点或生日事件落下纸花。
-- usage=按场景分别设置数量、颜色和透明度。钩子命中可单独关闭闪光，纸花可以排除生日事件。多人同屏时可限制角色范围。
-- parameters=开启冰棱和水滴、角色范围、冰棱数、融水数量、冰棱长度、不透明度 (%)、配色、开启钩子火花、火花数量、命中闪光、初速度、开启死亡余烬、事件范围、每次碎屑数、横向风力、火星、开启终点纸花、纸片数量、抛射速度、包含生日、颜色
-- tags=fog_fun_frost fog_fun_hook_sparks fog_fun_death_ash fog_fun_finish 凝霜与融水 钩尖火花 死亡灰烬 终点彩纸 fog.frost fog.sparks fog.ash fog.finish
-- groups=frost_on|冰棱和水滴,spark_on|钩子火花,ash_on|死亡余烬,party_on|终点纸花
-- conflicts=fog.frost,fog.sparks,fog.ash,fog.finish
-- imports=fog.frost|scope|frost_scope,fog.frost|shards|frost_shards,fog.frost|drops|frost_drops,fog.frost|length|frost_length,fog.frost|alpha|frost_alpha,fog.frost|color|frost_color,fog.sparks|scope|spark_scope,fog.sparks|count|spark_count,fog.sparks|flash|spark_flash,fog.sparks|power|spark_power,fog.sparks|alpha|spark_alpha,fog.sparks|color|spark_color,fog.ash|scope|ash_scope,fog.ash|count|ash_count,fog.ash|wind|ash_wind,fog.ash|ember|ash_ember,fog.ash|alpha|ash_alpha,fog.ash|color|ash_color,fog.finish|count|party_count,fog.finish|speed|party_speed,fog.finish|party|party_party,fog.finish|style|party_style,fog.finish|alpha|party_alpha,fog.finish|color|party_color

local o = weave.options
local cfg = {
    frost_on = o.choice("frost_on", "开启冰棱和水滴", 1, "开|关"),
    frost_scope = o.choice("frost_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    frost_shards = o.slider("frost_shards", "冰棱数", 11, 4, 21),
    frost_drops = o.slider("frost_drops", "融水数量", 10, 0, 24),
    frost_length = o.slider("frost_length", "冰棱长度", 9, 3, 20),
    frost_alpha = o.slider("frost_alpha", "不透明度 (%)", 80, 4, 100),
    frost_color = o.choice("frost_color", "配色", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    spark_on = o.choice("spark_on", "开启钩子火花", 1, "开|关"),
    spark_scope = o.choice("spark_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    spark_count = o.slider("spark_count", "火花数量", 16, 0, 42),
    spark_flash = o.choice("spark_flash", "命中闪光", 1, "开|关"),
    spark_power = o.slider("spark_power", "初速度", 155, 30, 400),
    spark_alpha = o.slider("spark_alpha", "不透明度 (%)", 80, 4, 100),
    spark_color = o.choice("spark_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    ash_on = o.choice("ash_on", "开启死亡余烬", 1, "开|关"),
    ash_scope = o.choice("ash_scope", "事件范围", 2, "自己|所有人"),
    ash_count = o.slider("ash_count", "每次碎屑数", 32, 4, 84),
    ash_wind = o.slider("ash_wind", "横向风力", 18, -80, 80),
    ash_ember = o.choice("ash_ember", "火星", 1, "开|关"),
    ash_alpha = o.slider("ash_alpha", "不透明度 (%)", 80, 4, 100),
    ash_color = o.choice("ash_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    party_on = o.choice("party_on", "开启终点纸花", 1, "开|关"),
    party_count = o.slider("party_count", "纸片数量", 52, 6, 100),
    party_speed = o.slider("party_speed", "抛射速度", 220, 80, 400),
    party_party = o.choice("party_party", "包含生日", 1, "开|关"),
    party_style = o.choice("party_style", "颜色", 1, "灰白|彩色|单色"),
    party_alpha = o.slider("party_alpha", "不透明度 (%)", 80, 4, 100),
    party_color = o.choice("party_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}

local frost, spark, ash, party = {}, {}, {}, {}
local groups = {frost = frost, spark = spark, ash = ash, party = party}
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
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function each(settings,fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if settings.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if settings.scope == 2 and not own or settings.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local function spawn(sparks,x,y,vx,vy,life,size,color,gravity,angle,spin,style)
    if #sparks>=384 then return end
    sparks[#sparks+1]={x=x,y=y,vx=vx,vy=vy,life=life,t=0,size=size,color=color,g=gravity,
        rot=angle or 0,spin=spin or 0,style=style or 1}
end
local function advance(sparks,dt)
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
local function drawSparks(settings)
    local sparks = settings.particles
    for _,p in ipairs(sparks) do
        local u=p.t/p.life
        local pulse=math.min(1,3*(1-u))
        local radius=p.size*(1-u*0.63)
        local alpha=math.floor(settings.alpha*pulse*2.55)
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

local ice, prior, lenses = {}, {}, {}
local time, last = 0, nil
local function clear(settings)
    table.clear(settings.particles)
    if settings == frost then table.clear(ice) end
    if settings == spark then table.clear(prior) table.clear(lenses) end
end
for _, settings in pairs(groups) do settings.particles = {} end
weave.on("session.reset", function()
    last = nil
    for _, settings in pairs(groups) do clear(settings) end
end)
weave.on("options.changed", function(key)
    local group = string.match(key, "^([a-z]+)_on$") or string.match(key, "^([a-z]+)_scope$")
    if groups[group] then clear(groups[group]) end
end)
local function draw(id,a,i,c)
    local x,y=a[i+1],a[i+2]
    if not frozen(a,i,c[1]) then
        if ice[id] and time-ice[id]<0.3 then
            for _=1,frost.drops do
                local t=math.random()*6.283
                spawn(frost.particles,x+math.cos(t)*14,y+math.sin(t)*14,math.cos(t)*24,math.random()*65-42,
                    0.3+math.random()*0.4,2.4,colors[frost.color],310,0,0,3)
            end
        end
        ice[id]=nil
        return
    end
    ice[id]=time
    local color=colors[frost.color]+math.floor(frost.alpha*2.55)
    for j=1,frost.shards do
        local a0=6.283*j/frost.shards+0.23*id
        local dx,dy=math.cos(a0),math.sin(a0)
        local tx,ty=x+dx*13,y+dy*13
        local len=frost.length*(0.75+0.35*math.sin(j*25.14+id+j*6.91+time*2))
        local ax,ay=tx+dx*len,ty+dy*len
        surface(tx-dy*3,ty+dx*3,color,ax,ay,0xFAFFFFCA,tx+dy*3,ty-dx*3,color,tx,ty,colors[frost.color])
    end
end
local function hook(id,a,i)
    local held=a[i+10]==5
    local edge=held and not prior[id]
    prior[id]=held
    if not edge then return end
    local x,y=a[i+11],a[i+12]
    local dir=math.atan2(a[i+2]-y,a[i+1]-x)
    if spark.flash==1 and #lenses<12 then table.insert(lenses,{x,y,0}) end
    for _=1,spark.count do
        local angle=dir+(math.random()-0.5)*3.3
        local v=spark.power*(0.4+math.random()*0.85)
        spawn(spark.particles,x,y,math.cos(angle)*v,math.sin(angle)*v,0.18+math.random()*0.34,
            1.5+math.random()*2,colors[spark.color],245,0,0,3)
    end
end
local function ashBurst(x, y)
    local sparks = ash.particles
    for j=1,ash.count do
        if #sparks>=384 then return end
        local a=math.random()*6.283
        local c=if j%4==0 and ash.ember==1 then 0xFF944600 elseif j%3==0 then colors[ash.color] else 0x443F4800
        local v=math.random()*76
        spawn(sparks,x+math.cos(a)*11,y+math.sin(a)*11,math.cos(a)*v+ash.wind,math.sin(a)*v-20,
            0.7+math.random()*0.78,3+math.random()*5,c,-100,a,math.sin(a)*7)
    end
end
local function partyBurst(x, y)
    local sparks = party.particles
    for j=1,party.count do
        if #sparks>=384 then return end
        local a=math.random()*1.8-0.9
        local v=party.speed*(0.6+math.random()*0.7)
        local c=if party.style==1 then (if j%2==0 then 0x7B859500 else 0xFAFDFF00) elseif party.style==2 then hue(math.random()) else colors[party.color]
        spawn(sparks,x,y,math.sin(a)*v,-math.cos(a)*v,
            1.2+math.random()*0.9,4.6,c,290,a,math.random()*15-7,2)
    end
end

weave.on("tick", function(t)
    if last == t then return end
    last = t
    if spark.on == 1 then each(spark, hook) end
    if ash.on ~= 1 and party.on ~= 1 then return end
    local events = weave.world.objects(4)
    for i = 1, #events, 4 do
        local kind = events[i]
        if ash.on == 1 and kind == 4 and (ash.scope ~= 1 or events[i + 3] == weave.game.local_id()) then
            ashBurst(events[i + 1], events[i + 2])
        elseif party.on == 1 and (kind == 5 or (kind == 7 and party.party == 1)) then
            partyBurst(events[i + 1], events[i + 2])
        end
    end
end)
weave.on("frame", function(dt)
    time += dt
    for _, settings in pairs(groups) do
        if settings.on == 1 then advance(settings.particles, dt) end
    end
    for i = #lenses, 1, -1 do
        lenses[i][3] += dt * 7
        if lenses[i][3] >= 1 then table.remove(lenses, i) end
    end
end)
weave.on("world.after_players", function()
    if frost.on == 1 then each(frost, draw) end
    for _, p in ipairs(lenses) do
        local r = 12 + 32 * p[3]
        glow(p[1], p[2], r, r, colors[spark.color], spark.alpha * 2.55 * (1 - p[3]), 20)
    end
    paint()
    drawSparks(frost)
    drawSparks(spark)
    drawSparks(ash)
    drawSparks(party)
    flush()
end)
