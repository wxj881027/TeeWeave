-- id=exora.departure
-- name=Exora 离场特效
-- version=1.0.0
-- default=0

-- 死亡地点升起灵魂、爱心、像素或分叉闪电。可按角色范围选择。
-- 操作 死亡碎片和灰烬已有 Best 和 Fog 独立包，本插件只保留差异效果。最多同时播放 16 处。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    style = o.choice("style", "外观", 1, "灵魂|爱心|像素|闪电"),
    life = o.slider("life", "持续时间 (ms)", 1000, 230, 2800),
    range = o.slider("range", "扩散距离", 68, 12, 140),
    count = o.slider("count", "数量", 14, 3, 36),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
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
local points={}
weave.on("session.reset",function() table.clear(points) end)
weave.on("tick",function()
    local c,ev=weave.world.clock(),weave.world.objects(4)
    if not c[6] then return end
    for i=1,#ev,4 do
        if ev[i]~=4 then continue end
        local id=ev[i+3]
        local own=id==c[4] or id==c[5]
        if cfg.scope==1 and id~=c[4+c[6]] or cfg.scope==2 and not own or cfg.scope==4 and own then continue end
        if #points>15 then table.remove(points,1) end
        points[#points+1]={ev[i+1],ev[i+2],time}
    end
end)
weave.on("world.after_players",function()
    for i=#points,1,-1 do
        local p=points[i]
        local f=(time-p[3])*1000/cfg.life
        if f>=1 then table.remove(points,i) continue end
        local x,y=p[1],p[2]
        local a=math.floor(cfg.alpha*2.55*(1-f^2))
        local c=colors[cfg.color]
        if cfg.style==1 then
            local px=x+math.sin(f*6)*12
            local py=y-f*cfg.range*1.3
            glow(px,py,24,23,c,a*0.8,20)
            for j=-7,7 do
                local hh=math.sqrt(64-j*j)+6+math.sin(f*10+j*0.92)*1.5
                quad(px+j,py,1.1,hh,0,c+a)
            end
            for sign=-1,1,2 do quad(px+sign*3,py-2,1.7,3.3,0,0x142C4F00+a) end
        elseif cfg.style==4 then
            for j=1,math.min(8,cfg.count) do
                local theta=j*2.4+0.4
                local ax,ay=x,y
                for n=1,8 do
                    local len=cfg.range*n*0.125*(1-(1-f)^4)
                    local t=theta+math.sin(n*j*7+math.floor(f*16))*0.16
                    local bx,by=x+math.cos(t)*len,y+math.sin(t)*len
                    stroke(ax,ay,bx,by,5,c+math.floor(a*0.27))
                    stroke(ax,ay,bx,by,1.4,c+a)
                    ax,ay=bx,by
                end
            end
        else
            for j=1,cfg.count do
                local r=cfg.range*(0.6+(j*0.29)%0.5)
                local px=x+math.cos(j*2.4)*r*f
                local py=y+math.sin(j*2.4)*r*0.48*f
                if cfg.style==2 then
                    py-=f*r
                    for sign=-1,1,2 do quad(px+sign*1.3,py,3.7,6.3,sign*0.66,c+a) end
                else
                    py+=r*(f*f-f*1.1)
                    quad(math.floor(px*0.25)*4,math.floor(py*0.25)*4,4,4,0,c+a)
                end
            end
        end
    end
    paint()
    flush()
end)
