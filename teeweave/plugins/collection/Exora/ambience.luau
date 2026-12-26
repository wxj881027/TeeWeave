-- id=exora.ambience
-- name=Exora 薄雾与天光
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=随时段在世界里投下斜光，低处积雾，雾团错速飘动。可单独调整光束与雾层。
-- usage=仅本机时间模式需要读取当前小时。拒绝时使用自选时刻。可以配合 Fog 环境光影中的昼夜调色，也可将光束、雾和漂浮雾团分别关到零。
-- parameters=时段、自选或回退时刻、光束亮度 (%)、光束数、雾浓度 (%)、雾高 (%)、漂浮雾团 (%)、雾色、配色、风速
-- tags=xc_ambience
-- permissions=clock.local
-- groups=mode|时刻,rays|光束和雾气

local o = weave.options
local cfg = {
    mode = o.choice("mode", "时段", 3, "黎明|正午|暮色|月夜|自选时间|本机时间"),
    hour = o.slider("hour", "自选或回退时刻", 19, 0, 23),
    rays = o.slider("rays", "光束亮度 (%)", 40, 0, 100),
    count = o.slider("count", "光束数", 9, 2, 18),
    fog = o.slider("fog", "雾浓度 (%)", 34, 0, 100),
    height = o.slider("height", "雾高 (%)", 38, 5, 100),
    mist = o.slider("mist", "漂浮雾团 (%)", 52, 0, 100),
    tint = o.choice("tint", "雾色", 1, "随时段|自选|彩虹"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    speed = o.slider("speed", "风速", 12, -60, 60),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function blend(a,b,weight)
    weight=math.clamp(weight,0,1)
    local function channel(k)
        local v=math.floor(a/k)%256
        return math.floor(v+((math.floor(b/k)%256)-v)*weight+0.5)*k
    end
    return channel(16777216)+channel(65536)+channel(256)
end
local localTime,due
weave.on("frame",function()
    if cfg.mode~=6 or not weave.allowed("clock.local") then localTime=nil due=nil return end
    if not due or time>=due then
        localTime=weave.game.local_hour()
        due=time+10
    end
end)
local presets={6,12,18,23}
weave.on("world.after_foreground",function()
    local b=weave.world.bounds()
    if not b[1] then return end
    local hour=presets[cfg.mode] or localTime or cfg.hour
    local light=math.cos((hour-12)*math.pi/12)
    local dawn=if hour<12 then 0xFFD09E00 else 0xFF987700
    local tint=blend(0xA0B9F300,0xE6FAFF00,(light+1)*0.5)
    tint=blend(tint,dawn,1-math.abs(light)*2.4)
    local l,r,t,bottom=b[1],b[3],b[2],b[4]
    local w,h=r-l,bottom-t
    if w<=0 or h<=0 then return end
    if cfg.rays>0 then
        local sign=if hour<12 then 1 else -1
        local sun=l+w*(if hour<12 then 0.15 else 0.85)
        for i=1,cfg.count do
            local x=l+w*(i/(cfg.count+1)+math.sin(i*19+time*0.19)*0.043)
            local j=0.6+math.sin(i*27+time*0.36)*0.3
            local width=w*math.min(0.1,0.84/cfg.count)*j
            local dest=x+(x-sun)*0.52+sign*0.22*w
            local top=tint+math.floor(cfg.rays*j)
            surface(x-width,t,tint,x,t,top,dest,bottom,tint,dest-width*2.7,bottom,tint)
            surface(x,t,top,x+width,t,tint,dest+width*2.7,bottom,tint,dest,bottom,tint)
        end
    end
    local c=if cfg.tint==2 then colors[cfg.color] elseif cfg.tint==3 then hue(time*0.03) else tint
    local high=h*cfg.height/100
    if cfg.fog>0 then
        local thick=c+math.floor(cfg.fog*1.8)
        surface(l,bottom-high,c,r,bottom-high,c,r,bottom,thick,l,bottom,thick)
    end
    if cfg.mist>0 then
        for i=1,19 do
            local x=l-w*0.21+((time*cfg.speed*(i%5+3)*0.26+i*758.24)%(w*1.42))
            local y=bottom-high*(0.48+math.sin(i*11+time*0.19)*0.34)
            glow(x,y,w*(0.12+0.018*(i%5)),high*(0.14+0.07*(i%4)),c,cfg.mist*0.36,12)
        end
    end
    paint()
end)
