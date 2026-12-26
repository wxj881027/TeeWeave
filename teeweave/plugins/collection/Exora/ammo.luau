-- id=exora.ammo
-- name=Exora 弹丸尾迹与命中特效
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=根据弹丸起点、速度和曲率计算尾迹，在墙面附近的弹丸和激光终点绘制弹孔、闪光和反弹火星。
-- usage=按武器选择尾迹，发射闪光、弹孔和火星另调。仅依据可见快照和静态墙面估算，遮挡、延迟和快速转弯可能导致偏差。轨迹和弹孔各保留最多 96 个。
-- parameters=开启弹丸尾迹、射手范围、限定范围时未知射手、颜色来源、配色、不透明度 (%)、手枪、霰弹、榴弹、尾迹时长 (ms)、起点宽度、头部光晕、弧线细分、开启命中特效、弹孔、弹孔保留秒数、大小 (%)、闪光 (%)、射击起点、火星数、来源
-- tags=xc_projectile_trail xc_impact_holes 弹丸彗尾 弹孔与命中火花 exora.comet exora.impacts
-- groups=trail_on|弹丸尾迹,impact_on|命中特效
-- conflicts=exora.comet,exora.impacts
-- imports=exora.comet|scope|trail_scope,exora.comet|unknown|trail_unknown,exora.comet|tint|trail_tint,exora.comet|color|trail_color,exora.comet|alpha|trail_alpha,exora.comet|gun|trail_gun,exora.comet|shotgun|trail_shotgun,exora.comet|grenade|trail_grenade,exora.comet|life|trail_life,exora.comet|width|trail_width,exora.comet|radius|trail_radius,exora.comet|segments|trail_segments,exora.impacts|scope|impact_scope,exora.impacts|unknown|impact_unknown,exora.impacts|tint|impact_tint,exora.impacts|color|impact_color,exora.impacts|alpha|impact_alpha,exora.impacts|style|impact_style,exora.impacts|seconds|impact_seconds,exora.impacts|size|impact_size,exora.impacts|flash|impact_flash,exora.impacts|muzzle|impact_muzzle,exora.impacts|sparks|impact_sparks,exora.impacts|weapon|impact_weapon

local o = weave.options
local cfg = {
    trail_on = o.choice("trail_on", "开启弹丸尾迹", 1, "开|关"),
    trail_scope = o.choice("trail_scope", "射手范围", 3, "自己|本体和分身|所有人|其他玩家"),
    trail_unknown = o.choice("trail_unknown", "限定范围时未知射手", 2, "显示|跳过"),
    trail_tint = o.choice("trail_tint", "颜色来源", 1, "按武器|自选|彩虹"),
    trail_color = o.choice("trail_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    trail_alpha = o.slider("trail_alpha", "不透明度 (%)", 80, 4, 100),
    trail_gun = o.choice("trail_gun", "手枪", 1, "开|关"),
    trail_shotgun = o.choice("trail_shotgun", "霰弹", 1, "开|关"),
    trail_grenade = o.choice("trail_grenade", "榴弹", 1, "开|关"),
    trail_life = o.slider("trail_life", "尾迹时长 (ms)", 86, 0, 340),
    trail_width = o.slider("trail_width", "起点宽度", 6, 1, 18),
    trail_radius = o.slider("trail_radius", "头部光晕", 21, 0, 60),
    trail_segments = o.slider("trail_segments", "弧线细分", 8, 2, 16),
    impact_on = o.choice("impact_on", "开启命中特效", 1, "开|关"),
    impact_scope = o.choice("impact_scope", "射手范围", 3, "自己|本体和分身|所有人|其他玩家"),
    impact_unknown = o.choice("impact_unknown", "限定范围时未知射手", 2, "显示|跳过"),
    impact_tint = o.choice("impact_tint", "颜色来源", 1, "按武器|自选|彩虹"),
    impact_color = o.choice("impact_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    impact_alpha = o.slider("impact_alpha", "不透明度 (%)", 80, 4, 100),
    impact_style = o.choice("impact_style", "弹孔", 2, "深色|冷却|命中色|关闭"),
    impact_seconds = o.slider("impact_seconds", "弹孔保留秒数", 5, 1, 30),
    impact_size = o.slider("impact_size", "大小 (%)", 100, 25, 260),
    impact_flash = o.slider("impact_flash", "闪光 (%)", 78, 0, 130),
    impact_muzzle = o.choice("impact_muzzle", "射击起点", 1, "开|关"),
    impact_sparks = o.slider("impact_sparks", "火星数", 6, 0, 18),
    impact_weapon = o.choice("impact_weapon", "来源", 1, "全部|只看弹丸|只看激光"),
}

local trail, impact = {}, {}
local groups = {trail = trail, impact = impact}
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function blend(a,b,weight)
    weight=math.clamp(weight,0,1)
    local function channel(k)
        local v=math.floor(a/k)%256
        return math.floor(v+((math.floor(b/k)%256)-v)*weight+0.5)*k
    end
    return channel(16777216)+channel(65536)+channel(256)
end
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function at(p, i, t)
    local u = p[i + 11] * t
    return p[i + 1] + p[i + 3] * u, p[i + 2] + p[i + 4] * u + p[i + 10] * u * u / 10000
end
local function accepts(cfg,id,c)
    if cfg.scope==3 then return true end
    if id<0 then return cfg.unknown==1 end
    local mine=id==c[4] or id==c[5]
    if cfg.scope==1 then return id==c[4+c[6]] end
    return if cfg.scope==2 then mine else not mine
end
local function tint(cfg,kind)
    if cfg.tint==2 then return colors[cfg.color] end
    if cfg.tint==3 then return hue(time*0.24) end
    if kind==3 then return 0xFFA55400 end
    if kind==2 then return 0xFF7F9800 end
    if kind==4 then return 0x70D8FF00 end
    return 0xFFE4A400
end
weave.on("world.before_players",function()
    if trail.on ~= 1 then return end
    local p,c=weave.world.objects(2),weave.world.clock()
    if not c[6] then return end
    local drawn=0
    for i=1,#p,12 do
        if drawn>=96 then break end
        local k=p[i+6]
        if not ((k==1 and trail.gun==1) or (k==2 and trail.shotgun==1) or (k==3 and trail.grenade==1)) then continue end
        if not accepts(trail,p[i+7],c) then continue end
        local age=(c[1]-1+c[3]-p[i+5])/c[2]
        if age<0 or age>12 then continue end
        local x,y=at(p,i,age)
        local tintColor=tint(trail,k)
        local tail=math.min(age,trail.life/1000)
        local boost=if k==3 then 1.4 else 1
        if trail.radius>0 then glow(x,y,trail.radius*boost,trail.radius*boost,tintColor,trail.alpha*1.8,14) end
        drawn+=1
        if tail<=0 then continue end
        local px,py,nx,ny=x,y,nil,nil
        local old=tintColor+math.floor(trail.alpha*2.55)
        local r=trail.width*boost*0.5
        for j=1,trail.segments do
            local f=j/trail.segments
            local bx,by=at(p,i,age-f*tail)
            local dx,dy=bx-px,by-py
            local dist=math.sqrt(dx*dx+dy*dy)
            if dist<0.001 then continue end
            nx,ny=nx or -dy*r/dist,ny or dx*r/dist
            local ax,ay=-dy*r*(1-f)/dist,dx*r*(1-f)/dist
            local fade=tintColor+math.floor(trail.alpha*2.55*(1-f)^1.3)
            surface(px+nx,py+ny,old,bx+ax,by+ay,fade,bx-ax,by-ay,fade,px-nx,py-ny,old)
            px,py,nx,ny,old=bx,by,ax,ay,fade
        end
    end
    paint()
end)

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
        local alpha=math.floor(impact.alpha*pulse*2.55)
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
local previous,lasers,holes,flashes={},{},{},{}
local last
local function reset()
    table.clear(previous)
    table.clear(lasers)
    table.clear(holes)
    table.clear(flashes)
    last=nil
    clearSparks()
end
weave.on("session.reset",reset)
weave.on("options.changed", function(key)
    if key == "impact_on" or key == "impact_scope" then reset() end
end)
weave.on("frame",advance)
local function flash(x,y,c)
    if impact.flash==0 then return end
    if #flashes>=64 then table.remove(flashes,1) end
    flashes[#flashes+1]={x,y,c,time}
end
local function hit(row,k)
    -- 只记录能追到实体表面的命中。传送、取消与离开视野本身都不画弹孔。
    if row[1]~=1 and row[1]~=3 or row[6]~=0 then return end
    local x,y=row[4],row[5]
    local c=tint(impact,k)
    if impact.style~=4 then
        if #holes>=96 then table.remove(holes,1) end
        holes[#holes+1]={x,y,c,time}
    end
    flash(x,y,c)
    local angle=math.atan2(row[8],row[7])
    for j=1,impact.sparks do
        local a=angle+(math.random()-0.5)*1.9
        local speed=math.random(42,136)*impact.size/100
        spawn(x,y,math.cos(a)*speed,math.sin(a)*speed,math.random(13,38)*0.01,1.3,c,147,0,0,3)
    end
end
weave.on("tick",function(tick,switched)
    if impact.on ~= 1 then return end
    local c=weave.world.clock()
    if not c[6] or switched or last and (tick<=last or tick-last>6) then reset() end
    if not c[6] then return end
    local seen={}
    local p=weave.world.objects(2)
    if impact.weapon~=3 then
        for i=1,math.min(#p,12*128),12 do
            local id,k,start=p[i],p[i+6],p[i+5]
            if not accepts(impact,p[i+7],c) or k<1 or k>3 or tick<start or tick-start>c[2]*12 then continue end
            local old=previous[id]
            if (not old or old[6]~=start) and impact.muzzle==1 and start>=tick-3 then flash(p[i+1],p[i+2],tint(impact,k)) end
            if old and old[6]==start then seen[id]=old
            else seen[id]=table.move(p,i,i+11,1,{}) end
        end
        if last then
            for id,old in pairs(previous) do
                if seen[id] and seen[id][6]==old[6] then continue end
                local x,y=at(old,1,math.max(0,last-old[6]-1)/c[2])
                local a,b=at(old,1,(tick-old[6])/c[2])
                if (x-a)^2+(y-b)^2<=512^2 then hit(weave.map.trace(x,y,a,b,2),old[7]) end
            end
        end
    end
    previous=seen
    local found={}
    if impact.weapon~=2 then
        local rows=weave.world.objects(1)
        for i=1,math.min(#rows,8*96),8 do
            local id,when,kind=rows[i],rows[i+5],rows[i+6]
            if kind>1 or when<=0 or tick-when>8 or when>tick or not accepts(impact,rows[i+7],c) then continue end
            found[id]=when
            if lasers[id]==when then continue end
            local x,y,a,b=rows[i+1],rows[i+2],rows[i+3],rows[i+4]
            local dx,dy=a-x,b-y
            local distance=math.sqrt(dx*dx+dy*dy)
            if distance<2 then continue end
            dx,dy=dx/distance,dy/distance
            if impact.muzzle==1 and not lasers[id] then flash(x,y,tint(impact,4)) end
            hit(weave.map.trace(a-dx*2,b-dy*2,a+dx*3,b+dy*3,2),4)
        end
    end
    lasers,last=found,tick
end)
weave.on("world.after_foreground",function()
    if impact.on ~= 1 then return end
    local r=impact.size*0.04
    for i=#holes,1,-1 do
        local p=holes[i]
        local age=time-p[4]
        if age>=impact.seconds or impact.style==4 then table.remove(holes,i) continue end
        local col=if impact.style==1 then 0x211D2900 elseif impact.style==2 then blend(p[3],0x211D2900,age*1.3) else p[3]
        local alpha=math.floor(impact.alpha*2.55*math.min(1,(impact.seconds-age)*2))
        quad(p[1],p[2],r*1.4,r*1.4,0.785,0x14121C00+alpha)
        quad(p[1],p[2],r,r,0,col+alpha)
    end
    for i=#flashes,1,-1 do
        local p=flashes[i]
        local v=1-(time-p[4])*6
        if v<=0 then table.remove(flashes,i) continue end
        glow(p[1],p[2],r*6*v,r*6*v,p[3],impact.flash*2*v,12)
    end
    paint()
    drawSparks()
    flush()
end)
