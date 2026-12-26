-- id=fog.lighting
-- name=Fog 环境光影
-- version=2.0.0
-- default=0
-- category=地图
-- description=把墙角遮蔽、昼夜调色、贴墙阴影、地形微光和随身灯组合成地图光影。保留聊天和 HUD。
-- usage=五组效果分别启用，随身灯默认关闭。昼夜按游戏内计时循环，也能固定时刻。读取本机小时需单独授权，未授权时回退到固定时刻。需要减少开销时可关闭墙角遮蔽或降低随身灯精度。
-- parameters=开启墙角遮蔽、阴影宽度、暗度 (%)、色调、开启昼夜调色、时间来源、初始或固定时刻、模拟一天 (秒)、调色强度 (%)、晨昏暖色、开启贴墙阴影、角色范围、投影距离、阴影颜色、不透明度 (%)、投影表面、开启冰面与死亡格微光、地形、最多地块、上升高度、漂浮速度 (%)、开启随身灯、照亮半径、过渡宽度、外围暗度 (%)、夜色、光心、过渡精度
-- tags=fog_ao fog_daycycle fog_wall_shadows fog_freeze_shimmer fog_flashlight 墙角柔光遮蔽 昼夜调色 墙边投影 冰面和死亡格微光 随身灯光 fog.ao fog.daylight fog.wall-shadow fog.shimmer fog.lantern
-- permissions=clock.local
-- groups=ao_on|墙角遮蔽,sun_on|昼夜调色,shadow_on|贴墙阴影,mist_on|冰面与死亡格微光,lamp_on|随身灯
-- conflicts=fog.ao,fog.daylight,fog.wall-shadow,fog.shimmer,fog.lantern
-- imports=fog.ao|width|ao_width,fog.ao|strength|ao_strength,fog.ao|tint|ao_tint,fog.daylight|drive|sun_drive,fog.daylight|hour|sun_hour,fog.daylight|period|sun_period,fog.daylight|amount|sun_amount,fog.daylight|glow|sun_glow,fog.wall-shadow|scope|shadow_scope,fog.wall-shadow|reach|shadow_reach,fog.wall-shadow|tone|shadow_tone,fog.wall-shadow|alpha|shadow_alpha,fog.wall-shadow|walls|shadow_walls,fog.shimmer|type|mist_type,fog.shimmer|count|mist_count,fog.shimmer|height|mist_height,fog.shimmer|rate|mist_rate,fog.shimmer|alpha|mist_alpha,fog.lantern|radius|lamp_radius,fog.lantern|fade|lamp_fade,fog.lantern|shade|lamp_shade,fog.lantern|tone|lamp_tone,fog.lantern|focus|lamp_focus,fog.lantern|quality|lamp_quality

local o = weave.options
local cfg = {
    ao_on = o.choice("ao_on", "开启墙角遮蔽", 1, "开|关"),
    ao_width = o.slider("ao_width", "阴影宽度", 9, 2, 16),
    ao_strength = o.slider("ao_strength", "暗度 (%)", 42, 5, 82),
    ao_tint = o.choice("ao_tint", "色调", 1, "冷灰|暖褐|墨黑"),
    sun_on = o.choice("sun_on", "开启昼夜调色", 1, "开|关"),
    sun_drive = o.choice("sun_drive", "时间来源", 1, "模拟循环|固定时间|本机时间"),
    sun_hour = o.slider("sun_hour", "初始或固定时刻", 17, 0, 23),
    sun_period = o.slider("sun_period", "模拟一天 (秒)", 480, 30, 4200),
    sun_amount = o.slider("sun_amount", "调色强度 (%)", 86, 0, 160),
    sun_glow = o.choice("sun_glow", "晨昏暖色", 1, "开|关"),
    shadow_on = o.choice("shadow_on", "开启贴墙阴影", 1, "开|关"),
    shadow_scope = o.choice("shadow_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    shadow_reach = o.slider("shadow_reach", "投影距离", 86, 24, 200),
    shadow_tone = o.choice("shadow_tone", "阴影颜色", 1, "墨黑|靛蓝|深棕"),
    shadow_alpha = o.slider("shadow_alpha", "不透明度 (%)", 60, 5, 100),
    shadow_walls = o.choice("shadow_walls", "投影表面", 2, "地面|地面和墙|加天花板"),
    mist_on = o.choice("mist_on", "开启冰面与死亡格微光", 1, "开|关"),
    mist_type = o.choice("mist_type", "地形", 1, "两种|仅冰面|仅死亡格"),
    mist_count = o.slider("mist_count", "最多地块", 76, 4, 180),
    mist_height = o.slider("mist_height", "上升高度", 33, 8, 90),
    mist_rate = o.slider("mist_rate", "漂浮速度 (%)", 100, 10, 220),
    mist_alpha = o.slider("mist_alpha", "不透明度 (%)", 80, 4, 100),
    lamp_on = o.choice("lamp_on", "开启随身灯", 2, "开|关"),
    lamp_radius = o.slider("lamp_radius", "照亮半径", 218, 80, 650),
    lamp_fade = o.slider("lamp_fade", "过渡宽度", 110, 20, 380),
    lamp_shade = o.slider("lamp_shade", "外围暗度 (%)", 67, 5, 90),
    lamp_tone = o.choice("lamp_tone", "夜色", 1, "靛蓝|深黑|墨绿|褐暖"),
    lamp_focus = o.choice("lamp_focus", "光心", 1, "跟随角色|向瞄准方向"),
    lamp_quality = o.choice("lamp_quality", "过渡精度", 2, "低|中|高"),
}

local ao, sun, shadow, mist, lamp = {}, {}, {}, {}, {}
local groups = {ao = ao, sun = sun, shadow = shadow, mist = mist, lamp = lamp}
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
-- 仅在越过几个地图格后重取邻域，连续帧复用结果。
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

-- 墙角遮蔽只缓存可见分块，关闭时释放缓存。
local page, serial, age, current = {}, 0, 0, ""
local function clear()
    for _,p in pairs(page) do if p.allocated then weave.draw.release(p.id) end end
    table.clear(page)
    serial,age = 0,0
end
weave.on("session.reset", clear)
weave.on("game.map_ready", clear)
local function visible(style, drawBlock)
    if style ~= current then clear() current = style end
    local rect = weave.world.bounds()
    if not rect[1] then return end
    local cx,cy = math.floor((rect[1]+rect[3])/896),math.floor((rect[2]+rect[4])/896)
    age += 1
    local quota = 7
    for key,p in pairs(page) do
        if p.age < age-4 then
            if p.allocated then weave.draw.release(p.id) end
            page[key] = nil
        end
    end
    for yy = math.max(cy-4, math.floor(rect[2]/448)), math.min(cy+4, math.floor(rect[4]/448)) do
        for xx = math.max(cx-6, math.floor(rect[1]/448)), math.min(cx+6, math.floor(rect[3]/448)) do
            local key = yy*131072+xx
            local p = page[key]
            if not p and quota > 0 then
                serial += 1
                quota -= 1
                local geometry = drawBlock(xx*14, yy*14)
                p = {id=serial, age=age, empty=#geometry==0}
                if not p.empty then
                    p.allocated = weave.draw.cache(p.id, geometry)
                    if not p.allocated then p.fallback = geometry end
                end
                page[key] = p
            end
            if p then
                p.age = age
                if p.fallback then weave.draw.sprites(p.fallback)
                elseif p.allocated and not weave.draw.cached(p.id) then page[key] = nil end
            end
        end
    end
end
local function push(a,x,y,w,h,angle,c)
    local n = #a
    a[n+1],a[n+2],a[n+3],a[n+4],a[n+5],a[n+6] = x,y,w,h,angle,c
end

local tint={0x0C132500,0x2B171100,0}
local function build(x,y)
    local cells=weave.map.region(x-1,y-1,16,16,0)
    local quads={}
    if #cells<256 then return quads end
    local function wall(k)
        local tile=cells[k]%256
        return tile==1 or tile==3
    end
    for j=0,13 do
        for i=0,13 do
            local k=i+18+j*16
            if wall(k) then continue end
            local cx,cy=(x+i)*32+16,(y+j)*32+16
            -- 最密的棋盘格中有 392 条边，每条边只提交两层。
            for s=-1,1,2 do
                for step=1,2 do
                    local width=if step==1 then ao.width else ao.width*0.43
                    local c=tint[ao.tint]+math.floor(ao.strength*(if step==1 then 0.83 else 1.6))
                    local offset=(16-width/2)*s
                    if wall(k+s) then push(quads,cx+offset,cy,width,32,0,c) end
                    if wall(k+16*s) then push(quads,cx,cy+offset,32,width,0,c) end
                end
            end
        end
    end
    return quads
end
weave.on("world.after_background",function()
    if ao.on ~= 1 then return end
    visible(ao.width*10000+ao.tint*100+ao.strength,build)
end)

local time,hour,check=0,nil,0
weave.on("frame",function(dt)
    time+=math.max(0,dt)
    if sun.on==1 and sun.drive==3 and weave.allowed("clock.local") and time>=check then
        hour=weave.game.local_hour()
        check=time+12
    end
end)
local spots,lastX,lastY,settings,nextTick={},nil,nil,nil,nil
local function clearArea() spots,lastX,lastY,settings,nextTick={},nil,nil,nil,nil end
local function gather(t,layer,key,accept)
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local x,y=math.floor(a[2]/32),math.floor(a[3]/32)
    if settings==key and lastX and math.abs(x-lastX)<=3 and math.abs(y-lastY)<=3 then return end
    if settings==key and nextTick and t>=nextTick-5 and t<nextTick then return end
    lastX,lastY,settings,nextTick=x,y,key,t+5
    local width,height=65,43
    local grid=weave.map.region(x-32,y-21,width,height,layer)
    table.clear(spots)
    for i,p in ipairs(grid) do
        if p==0 then continue end
        local kind=accept(p)
        if not kind then continue end
        local tx,ty=x-32+(i-1)%width,y-21+math.floor((i-1)/width)
        local d=(tx-x)^2+(ty-y)^2
        table.insert(spots,{tx*32+16,ty*32+16,kind,d})
    end
    if #spots>1 then table.sort(spots,function(a,b) return a[4]<b[4] end) end
end
local function classify(p)
    local k,f=p%256,bit32.extract(p,8,8)
    if mist.type~=2 and (k==2 or f==2) then return 2 end
    if mist.type~=3 and (k==9 or k==12 or k==144 or f==9 or f==12 or f==144) then return 1 end
end
weave.on("session.reset", clearArea)
weave.on("game.map_ready", clearArea)
weave.on("options.changed", function(key)
    if key == "ao_on" and ao.on ~= 1 then clear() end
    if key == "mist_on" then clearArea() end
end)
weave.on("tick", function(t)
    if mist.on == 1 then gather(t, 0, mist.type, classify) end
end)
local function glints()
    for i=1,math.min(#spots,mist.count) do
        local p=spots[i]
        local c=if p[3]==2 then 0xFF7E5200 else 0x92DFFF00
        local u=(time*mist.rate*0.006+p[1]*0.037+p[2]*0.013)%1
        local q=math.sin(math.pi*u)
        local x,y=p[1]+math.sin(u*6.283+p[2]/16)*10,p[2]-u*mist.height
        glow(x,y,6+u*5,13,c,q*mist.alpha*0.94,8)
        quad(x,y,2,1+3*q,u*2,c+math.floor(mist.alpha*2.55*q))
    end
end
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if shadow.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if shadow.scope == 2 and not own or shadow.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end

local directions={{0,1},{-1,0},{1,0},{0,-1}}
local inks={0x00000000,0x060C2B00,0x26141100}
local shown
local function shade(_,a,i)
    if shown>=24 then return end
    shown+=1
    local x,y=a[i+1],a[i+2]
    for k=1,if shadow.walls==1 then 1 elseif shadow.walls==2 then 3 else 4 do
        local dx,dy=directions[k][1],directions[k][2]
        local p=weave.map.trace(x,y,x+dx*shadow.reach,y+dy*shadow.reach,0)
        if not p[1] or p[1]==0 then continue end
        local distance=math.sqrt((p[2]-x)^2+(p[3]-y)^2)
        local cover=1-distance/shadow.reach
        if cover<=0 then continue end
        for j=1,5 do
            local width=math.max(2,48-6*j-14*cover)
            local depth=(2.6-0.32*j)*(1+0.4*cover)
            quad(p[2]-dx*(0.5+j),p[3]-dy*(0.5+j),width,depth,dx*1.5707963,
                inks[shadow.tone]+math.floor(cover*shadow.alpha*(1.9-0.3*j)))
        end
    end
end
weave.on("world.before_players", function()
    if mist.on == 1 then glints() end
    if shadow.on == 1 then shown = 0 each(shade) end
    paint()
    flush()
end)

local function daylight(r)
    if not r[1] or sun.amount==0 then return end
    local h=if sun.drive==1 then (sun.hour+time*24/sun.period)%24 elseif sun.drive==3 and hour then hour else sun.hour
    local level=math.cos((h-12)*math.pi/12)
    local cool=math.clamp(0.43-level*0.72,0,1)
    local warm=math.max(0,1-math.abs(level-0.09)*2.5)
    local function tint(c,amount)
        local alpha=math.floor(amount*sun.amount/100)
        if alpha>0 then quad((r[1]+r[3])/2,(r[2]+r[4])/2,r[3]-r[1],r[4]-r[2],0,c+alpha) end
    end
    tint(0x0A184300,cool*109)
    if sun.glow==1 then tint(if h<12 then 0xFFC77600 else 0xFD743600,warm*52) end
    flush()
end
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end

local night={0x0A122500,0,0x041C1B00,0x24130B00}
local function light(r)
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] or not r[1] then return end
    local x,y=a[2],a[3]
    if lamp.focus==2 then
        local dx,dy=aim(a[6])
        x+=dx*lamp.radius*0.55
        y+=dy*lamp.radius*0.55
    end
    local radius,border=lamp.radius,lamp.fade
    local extent=radius+border
    local color=night[lamp.tone]
    local dark=math.floor(lamp.shade*2.55)
    -- 最外圈包住相机画面。圆周上的每个顶点负责从亮区向外平滑过渡。
    local w=math.max(math.abs(x-r[1]),math.abs(x-r[3]))
    local h=math.max(math.abs(y-r[2]),math.abs(y-r[4]))
    local outside=math.max(extent+1,math.sqrt(w*w+h*h)*1.02)
    local steps=16+16*lamp.quality
    local bands=2+lamp.quality
    local lastX,lastY=1,0
    for i=1,steps do
        local t=i*6.283185307/steps
        local dx,dy=math.cos(t),math.sin(t)
        local inner,low=radius,color
        for j=1,bands+1 do
            local u=math.min(1,j/bands)
            local outer=if j>bands then outside else radius+border*u
            local high=color+math.floor(dark*u*u*(3-2*u))
            surface(x+inner*lastX,y+inner*lastY,low,
                x+outer*lastX,y+outer*lastY,high,
                x+outer*dx,y+outer*dy,high,
                x+inner*dx,y+inner*dy,low)
            inner,low=outer,high
        end
        lastX,lastY=dx,dy
    end
    paint()
end
weave.on("world.after_foreground", function()
    if sun.on ~= 1 and lamp.on ~= 1 then return end
    local rect = weave.world.bounds()
    if not rect[1] then return end
    if sun.on == 1 then daylight(rect) end
    if lamp.on == 1 then light(rect) end
end)
