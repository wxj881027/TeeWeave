-- id=exora.impacts
-- name=Exora 弹孔与命中火花
-- version=1.0.0
-- default=0

-- 在确认贴近实体墙面的弹丸和激光终点画弹孔、闪光和反弹火星。可开启射击起点闪光。
-- 操作 按相邻快照的消失区间和激光终点查墙，不读取服务端命中结果。延迟、遮挡、快速转弯可能产生误差。最多保留 96 个弹孔。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "射手范围", 3, "自己|本体和分身|所有人|其他玩家"),
    unknown = o.choice("unknown", "限定范围时未知射手", 2, "显示|跳过"),
    tint = o.choice("tint", "颜色来源", 1, "按武器|自选|彩虹"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    style = o.choice("style", "弹孔", 2, "深色|冷却|命中色|关闭"),
    seconds = o.slider("seconds", "弹孔保留秒数", 5, 1, 30),
    size = o.slider("size", "大小 (%)", 100, 25, 260),
    flash = o.slider("flash", "闪光 (%)", 78, 0, 130),
    muzzle = o.choice("muzzle", "射击起点", 1, "开|关"),
    sparks = o.slider("sparks", "火星数", 6, 0, 18),
    weapon = o.choice("weapon", "来源", 1, "全部|只看弹丸|只看激光"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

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
local function accepts(id,c)
    if cfg.scope==3 then return true end
    if id<0 then return cfg.unknown==1 end
    local mine=id==c[4] or id==c[5]
    if cfg.scope==1 then return id==c[4+c[6]] end
    return if cfg.scope==2 then mine else not mine
end
local function tint(kind)
    if cfg.tint==2 then return colors[cfg.color] end
    if cfg.tint==3 then return hue(time*0.24) end
    if kind==3 then return 0xFFA55400 end
    if kind==2 then return 0xFF7F9800 end
    if kind==4 then return 0x70D8FF00 end
    return 0xFFE4A400
end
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
        local alpha=math.floor(cfg.alpha*pulse*2.55)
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
weave.on("frame",advance)
local function flash(x,y,c)
    if cfg.flash==0 then return end
    if #flashes>=64 then table.remove(flashes,1) end
    flashes[#flashes+1]={x,y,c,time}
end
local function hit(row,k)
    -- 只记录能追到实体表面的命中。传送、取消与离开视野本身都不画弹孔。
    if row[1]~=1 and row[1]~=3 or row[6]~=0 then return end
    local x,y=row[4],row[5]
    local c=tint(k)
    if cfg.style~=4 then
        if #holes>=96 then table.remove(holes,1) end
        holes[#holes+1]={x,y,c,time}
    end
    flash(x,y,c)
    local angle=math.atan2(row[8],row[7])
    for j=1,cfg.sparks do
        local a=angle+(math.random()-0.5)*1.9
        local speed=math.random(42,136)*cfg.size/100
        spawn(x,y,math.cos(a)*speed,math.sin(a)*speed,math.random(13,38)*0.01,1.3,c,147,0,0,3)
    end
end
weave.on("tick",function(tick,switched)
    local c=weave.world.clock()
    if not c[6] or switched or last and (tick<=last or tick-last>6) then reset() end
    if not c[6] then return end
    local seen={}
    local p=weave.world.objects(2)
    if cfg.weapon~=3 then
        for i=1,math.min(#p,12*128),12 do
            local id,k,start=p[i],p[i+6],p[i+5]
            if not accepts(p[i+7],c) or k<1 or k>3 or tick<start or tick-start>c[2]*12 then continue end
            local old=previous[id]
            if (not old or old[6]~=start) and cfg.muzzle==1 and start>=tick-3 then flash(p[i+1],p[i+2],tint(k)) end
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
    if cfg.weapon~=2 then
        local rows=weave.world.objects(1)
        for i=1,math.min(#rows,8*96),8 do
            local id,when,kind=rows[i],rows[i+5],rows[i+6]
            if kind>1 or when<=0 or tick-when>8 or when>tick or not accepts(rows[i+7],c) then continue end
            found[id]=when
            if lasers[id]==when then continue end
            local x,y,a,b=rows[i+1],rows[i+2],rows[i+3],rows[i+4]
            local dx,dy=a-x,b-y
            local distance=math.sqrt(dx*dx+dy*dy)
            if distance<2 then continue end
            dx,dy=dx/distance,dy/distance
            if cfg.muzzle==1 and not lasers[id] then flash(x,y,tint(4)) end
            hit(weave.map.trace(a-dx*2,b-dy*2,a+dx*3,b+dy*3,2),4)
        end
    end
    lasers,last=found,tick
end)
weave.on("world.after_foreground",function()
    local r=cfg.size*0.04
    for i=#holes,1,-1 do
        local p=holes[i]
        local age=time-p[4]
        if age>=cfg.seconds or cfg.style==4 then table.remove(holes,i) continue end
        local col=if cfg.style==1 then 0x211D2900 elseif cfg.style==2 then blend(p[3],0x211D2900,age*1.3) else p[3]
        local alpha=math.floor(cfg.alpha*2.55*math.min(1,(cfg.seconds-age)*2))
        quad(p[1],p[2],r*1.4,r*1.4,0.785,0x14121C00+alpha)
        quad(p[1],p[2],r,r,0,col+alpha)
    end
    for i=#flashes,1,-1 do
        local p=flashes[i]
        local v=1-(time-p[4])*6
        if v<=0 then table.remove(flashes,i) continue end
        glow(p[1],p[2],r*6*v,r*6*v,p[3],cfg.flash*2*v,12)
    end
    paint()
    drawSparks()
    flush()
end)
