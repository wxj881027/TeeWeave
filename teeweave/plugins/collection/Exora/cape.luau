-- id=exora.cape
-- name=Exora 风动披风
-- version=1.0.0
-- default=0

-- 披风随移动方向、跳跃、钩索和风力摆动，可调内衬、滚边、剪裁和发光。
-- 操作 按角色位置模拟布料，每帧最多 12 名角色。换图、传送或长时间离屏后重新展开。只用几何图形，不加载外部图片。
local o = weave.options
local cfg = {
    shape = o.choice("shape", "剪裁", 1, "经典|尖角|破边|王室毛领"),
    pattern = o.choice("pattern", "图案", 3, "纯色|横条|渐变"),
    look = o.choice("look", "材质", 3, "能量|霓虹|布料"),
    trim = o.choice("trim", "边饰", 2, "无|滚边|绒毛"),
    inner = o.choice("inner", "内衬", 1, "深色|薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    dye = o.choice("dye", "颜色来源", 1, "配色|彩虹|皮肤"),
    color = o.choice("color", "主色", 4, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    edge = o.choice("edge", "滚边色", 6, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    length = o.slider("length", "长度 (%)", 100, 40, 200),
    width = o.slider("width", "宽度 (%)", 100, 50, 180),
    wind = o.slider("wind", "风力 (%)", 94, 0, 200),
    react = o.slider("react", "速度和钩索响应 (%)", 85, 0, 200),
    wave = o.choice("wave", "流光", 1, "开|关"),
    sparks = o.choice("sparks", "高速火星", 1, "开|关"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local function blend(a,b,weight)
    weight=math.clamp(weight,0,1)
    local function channel(k)
        local v=math.floor(a/k)%256
        return math.floor(v+((math.floor(b/k)%256)-v)*weight+0.5)*k
    end
    return channel(16777216)+channel(65536)+channel(256)
end
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if cfg.scope == 2 and not own or cfg.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end
local tracks,time,step,drawn={},0,0,0
weave.on("session.reset",function() table.clear(tracks) time=0 end)
weave.on("frame",function(dt)
    step=math.clamp(dt,0,0.05)
    time+=step
end)
local function tint(id)
    if cfg.dye==2 then return hue(time*0.19+id*0.13) end
    if cfg.dye==3 then
        local c=weave.world.colors(id)
        if c[1] then return c[1]-c[1]%256 end
    end
    return colors[cfg.color]
end
local function thread(key,x,y,face,vx,vy,pull,tail)
    local scarf=cfg.tails~=nil
    local length=cfg.length*(if scarf then (tail==2 and 0.36 or 0.48) else 0.46)
    local num=if scarf then 10 else 13
    local segment=length/num
    local s=tracks[key]
    if not s or time-s.seen>0.2 or (x-s.x)^2+(y-s.y)^2>120^2 or s.length~=length then
        s={x=x,y=y,acc=0,length=length,face=face}
        for j=1,num do
            local px,py=x+face*j*segment*0.8,y+j*segment*0.6
            s[j]={x=px,y=py,ox=px,oy=py}
        end
        tracks[key]=s
    end
    s.seen=time
    s.acc+=step*90
    local cycles=math.floor(s.acc)
    s.acc-=cycles
    local wind=cfg.wind*0.01
    local reaction=cfg.react*0.01
    local push=math.min(12,math.abs(vx)+pull*3)
    for t=1,cycles do
        local ax=s.x+(x-s.x)*t/cycles
        local ay=s.y+(y-s.y)*t/cycles
        s.face+=(face-s.face)*0.18
        local turn=if s.face<0 then -1 else 1
        local phase=time*5.1+tail*1.5+key*0.3
        local prev=math.atan2(if scarf then 0.16 else 0.42,s.face)
        for j,p in ipairs(s) do
            local f=j/num
            local gust=math.sin(phase-j*0.37)*wind*(0.12+f*0.24)
            local lift=(if tail==2 then 0.35 else 0)+gust
            local dx=s.face*(0.55+push*0.11*reaction)-math.clamp(vx,-12,12)*0.035*reaction
            local dy=(if scarf then 0.16+f*0.6 else 0.45+f*0.65)+lift-math.clamp(vy,-16,16)*0.045*reaction
            local xp=p.x+(p.x-p.ox)*0.88+dx*0.48
            local yp=p.y+(p.y-p.oy)*0.88+dy*0.48
            local rest=math.atan2(dy,dx)
            local desired=math.atan2(yp-ay,xp-ax)
            local bias=rest-desired
            desired+=math.atan2(math.sin(bias),math.cos(bias))*(0.32-f*0.2)
            local diff=desired-prev
            local angle=prev+math.clamp(math.atan2(math.sin(diff),math.cos(diff)),-0.42,0.42)
            p.ox,p.oy=p.x,p.y
            p.x,p.y=ax+math.cos(angle)*segment,ay+math.sin(angle)*segment
            p.nx,p.ny=-math.sin(angle)*turn,math.cos(angle)*turn
            ax,ay,prev=p.x,p.y,angle
        end
    end
    -- 将不足一个模拟步间的位移平滑分摊到布料上，避免高帧率时领口离开角色。
    if cycles==0 then
        for j,p in ipairs(s) do
            local w=1-j/num
            p.x+=(x-s.x)*w
            p.y+=(y-s.y)*w
        end
    end
    s.x,s.y=x,y
    return s
end

local function ribbon(id,a,i,c)
    if drawn>=12 then return end
    local scarf=cfg.tails~=nil
    local vx,vy=a[i+3],a[i+4]
    local face=if math.abs(vx)>1 then (if vx>0 then -1 else 1) else (if math.cos(a[i+5])>=0 then -1 else 1)
    local pull=if a[i+10]==5 then 1 else 0
    local x,y=a[i+1]+face*8,a[i+2]+(if scarf then 6 else -3)
    local outer=tint(id)
    local inner=if cfg.inner and cfg.inner>1 then colors[cfg.inner-1] else blend(outer,0x12204000,0.68)
    local trim=colors[cfg.edge]
    local opacity=math.floor(cfg.alpha*2.55)
    local cloth=if cfg.look==2 then inner else outer
    local border=if cfg.look==1 then blend(outer,0xFFFFFF00,0.7) else trim
    local span=if scarf then 2.65 else 8.5
    local tails=cfg.tails or 1
    drawn+=1
    for tail=tails,1,-1 do
        local s=thread(id*2+tail,x,y,face,vx,vy,pull,tail)
        local lx,ly,rx,ry=x,y-span,x,y+span
        local old=cloth
        for j,p in ipairs(s) do
            local f=j/#s
            local pulse=if cfg.wave==1 then math.max(0,1-math.abs((time*0.8)%1.6-0.2-f)*6) else 0
            local panel=cloth
            if cfg.pattern==2 and j%4==1 then panel=trim old=panel
            elseif cfg.pattern==3 then panel=blend(cloth,inner,f) end
            local ripples=math.sin(f*13-time*3.5)*0.11
            panel=blend(panel,0xFFFFFF00,pulse*0.75+math.max(0,ripples))
            local w=span*cfg.width*0.01
            if not scarf then
                w*=0.7+0.52*f
                if cfg.shape==2 then w*=math.min(1,(1-f)*3.2)
                elseif cfg.shape==3 then w*=1+math.sin(j*2.4)*0.19
                elseif cfg.shape==4 then w*=1.25 end
            end
            local nx,ny=p.nx or -0.6*face,p.ny or 0.8
            local ax,ay,bx,by=p.x-nx*w,p.y-ny*w,p.x+nx*w,p.y+ny*w
            local a1=if cfg.look==1 then math.floor(opacity*(1-0.5*f)) else opacity
            local dark=blend(panel,inner,0.54)
            surface(lx,ly,old+a1,ax,ay,panel+a1,bx,by,dark+a1,rx,ry,blend(old,inner,0.54)+a1)
            if cfg.look<=2 then
                local halo=outer+math.floor(opacity*0.22)
                surface(lx,ly,halo,ax,ay,halo,ax-nx*5,ay-ny*5,outer,lx-nx*5,ly-ny*5,outer)
                surface(rx,ry,halo,bx,by,halo,bx+nx*5,by+ny*5,outer,rx+nx*5,ry+ny*5,outer)
            end
            if cfg.trim~=1 or cfg.look==2 then
                stroke(lx,ly,ax,ay,1.25,border+opacity)
                stroke(rx,ry,bx,by,1.25,border+opacity)
                if cfg.trim==3 then
                    quad(ax,ay,3.2,2.8,j,border+opacity)
                    quad(bx,by,3.2,2.8,-j,border+opacity)
                end
            end
            if scarf and cfg.look==3 then stroke(ax,ay,bx,by,0.44,inner+math.floor(opacity*0.7)) end
            lx,ly,rx,ry,old=ax,ay,bx,by,panel
        end
        if cfg.trim~=1 then stroke(lx,ly,rx,ry,1.7,border+opacity) end
        if cfg.fringe==1 or cfg.shape==3 then
            local dx,dy=s[#s].x-s[#s-1].x,s[#s].y-s[#s-1].y
            local cnt=if scarf then 4 else 6
            for j=0,cnt do
                local t=j/cnt
                local ax,ay=lx+(rx-lx)*t,ly+(ry-ly)*t
                local rag=0.6+math.sin(j*1.9)*0.32
                stroke(ax,ay,ax+dx*rag,ay+dy*rag,if scarf then 0.9 else 2.8,border+opacity)
            end
        end
        if cfg.sparks==1 and vx*vx+vy*vy>18 then
            for j=1,6 do
                local t=(time*2.2+j*0.33)%1
                local px=lx+(rx-lx)*((j*0.41)%1)-vx*t*2
                local py=ly+(ry-ly)*((j*0.41)%1)-vy*t*2-t*t*9
                quad(px,py,1.6,1.6,j+t*4,border+math.floor(opacity*(1-t)))
            end
        end
    end
end
weave.on("world.before_players",function()
    drawn=0
    each(ribbon)
    paint()
    flush()
end)
weave.on("world.after_players",function()
    if cfg.shape and cfg.shape~=4 then return end
    local count=0
    each(function(id,a,i)
        count+=1
        if count>12 then return end
        local outer=tint(id)
        local alpha=math.floor(cfg.alpha*2.55)
        local col=colors[cfg.edge]
        local x,y=a[i+1],a[i+2]+6
        for k=-6,6 do
            local px=x+k*2
            local py=y+1.6-k*k*0.07
            local c=if cfg.pattern==2 and (k+6)%4==1 then col else outer
            quad(px,py+1,3,4,-k*0.09,blend(c,0x1C1B3600,0.56)+alpha)
            quad(px,py-0.5,3,3,-k*0.09,c+alpha)
            if cfg.shape==4 then quad(px,py-2,3.1,2.8,k*0.4,col+alpha) end
        end
    end)
    flush()
end)
