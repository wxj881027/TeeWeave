-- id=fusion.gradient
-- name=Fusion 皮肤光谱
-- version=1.1.0
-- default=0
-- category=外观
-- description=用两端颜色给身体贴图染色，可同步脚部色彩和身后光晕。
-- usage=使用双端线性渐变。脚部使用尾色，不改变联机皮肤。
-- parameters=角色范围、起点色、终点色、渐变方向、动画速度 (%)、着色强度 (%)、同步双脚、光晕 (%)
-- tags=fc_skin_gradient
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    a = o.choice("a", "起点色", 3, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    b = o.choice("b", "终点色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    direction = o.choice("direction", "渐变方向", 1, "对角|竖直|水平|旋转"),
    speed = o.slider("speed", "动画速度 (%)", 100, 0, 400),
    strength = o.slider("strength", "着色强度 (%)", 85, 0, 100),
    feet = o.choice("feet", "同步双脚", 1, "开|关"),
    light = o.slider("light", "光晕 (%)", 45, 0, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function blend(a,b,weight)
    weight=math.clamp(weight,0,1)
    local function channel(k)
        local v=math.floor(a/k)%256
        return math.floor(v+((math.floor(b/k)%256)-v)*weight+0.5)*k
    end
    return channel(16777216)+channel(65536)+channel(256)
end
local set = weave.render.set
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local row = weave.world.actor(weave.game.local_id())
        if row[1] then fn(row[1],row,1,clock) end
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

local function paintTee(id)
    local t=time*cfg.speed/100
    local angle=cfg.direction==1 and 0.78 or cfg.direction==2 and 1.57 or cfg.direction==3 and 0 or (t*1.75)%6.2831853
    local pulse=0.5-0.5*math.cos(t*2)
    local a,b=colors[cfg.a],colors[cfg.b]
    local base=weave.world.colors(id)
    if not base[1] then return end
    local first=blend(base[1],blend(a,b,pulse),cfg.strength/100)
    local last=blend(base[1],blend(b,a,pulse),cfg.strength/100)
    weave.render.gradient(id,first+255,last+255,angle)
    if cfg.feet==1 then weave.render.set(id,"feet",last+255) end
end
local function light(id,a,i)
    local c=blend(colors[cfg.a],colors[cfg.b],0.5+0.5*math.sin(time*cfg.speed/100))
    glow(a[i+1],a[i+2]-5,56,52,c,cfg.light*2.3,16)
end
weave.on("render.players",function() if cfg.strength>0 then each(paintTee) end end)
weave.on("world.before_players",function() if cfg.light>0 then each(light) paint() end end)
