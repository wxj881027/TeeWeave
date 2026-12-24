-- id=exora.comet
-- name=Exora 弹丸彗尾
-- version=1.0.0
-- default=0

-- 按弹丸起点、速度和曲率回算短段尾迹。子弹、霰弹和榴弹可独立开关。
-- 操作 只用当前快照可见的弹丸计算，基于弹丸记录的起始状态。不推断尚未出现的发射物。最多绘制 96 条轨迹。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "射手范围", 3, "自己|本体和分身|所有人|其他玩家"),
    unknown = o.choice("unknown", "限定范围时未知射手", 2, "显示|跳过"),
    tint = o.choice("tint", "颜色来源", 1, "按武器|自选|彩虹"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    gun = o.choice("gun", "手枪", 1, "开|关"),
    shotgun = o.choice("shotgun", "霰弹", 1, "开|关"),
    grenade = o.choice("grenade", "榴弹", 1, "开|关"),
    life = o.slider("life", "尾迹时长 (ms)", 86, 0, 340),
    width = o.slider("width", "起点宽度", 6, 1, 18),
    radius = o.slider("radius", "头部光晕", 21, 0, 60),
    segments = o.slider("segments", "弧线细分", 8, 2, 16),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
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
weave.on("world.before_players",function()
    local p,c=weave.world.objects(2),weave.world.clock()
    if not c[6] then return end
    local drawn=0
    for i=1,#p,12 do
        if drawn>=96 then break end
        local k=p[i+6]
        if not ((k==1 and cfg.gun==1) or (k==2 and cfg.shotgun==1) or (k==3 and cfg.grenade==1)) then continue end
        if not accepts(p[i+7],c) then continue end
        local age=(c[1]-1+c[3]-p[i+5])/c[2]
        if age<0 or age>12 then continue end
        local x,y=at(p,i,age)
        local tintColor=tint(k)
        local tail=math.min(age,cfg.life/1000)
        local boost=if k==3 then 1.4 else 1
        if cfg.radius>0 then glow(x,y,cfg.radius*boost,cfg.radius*boost,tintColor,cfg.alpha*1.8,14) end
        drawn+=1
        if tail<=0 then continue end
        local px,py,nx,ny=x,y,nil,nil
        local old=tintColor+math.floor(cfg.alpha*2.55)
        local r=cfg.width*boost*0.5
        for j=1,cfg.segments do
            local f=j/cfg.segments
            local bx,by=at(p,i,age-f*tail)
            local dx,dy=bx-px,by-py
            local dist=math.sqrt(dx*dx+dy*dy)
            if dist<0.001 then continue end
            nx,ny=nx or -dy*r/dist,ny or dx*r/dist
            local ax,ay=-dy*r*(1-f)/dist,dx*r*(1-f)/dist
            local fade=tintColor+math.floor(cfg.alpha*2.55*(1-f)^1.3)
            surface(px+nx,py+ny,old,bx+ax,by+ay,fade,bx-ax,by-ay,fade,px-nx,py-ny,old)
            px,py,nx,ny,old=bx,by,ax,ay,fade
        end
    end
    paint()
end)
