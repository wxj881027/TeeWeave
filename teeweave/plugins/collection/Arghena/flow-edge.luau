-- id=arghena.flow-edge
-- name=Arghena 流光轮廓
-- version=1.1.0
-- default=0
-- category=外观
-- description=本体和分身的皮肤边缘在两色之间过渡，可追随角色原色、呼吸和扫光。
-- usage=同一个角色同时使用 Qm「皮肤描边、变色和形变」且请求不同轮廓时，保留原版边线。外发光可独立关闭。
-- parameters=生效角色、动效、起点色、终点色、跟随皮肤原色、线宽 (十分之一像素)、动画速度 (%)、外发光 (%)、扩散半径、不透明度 (%)
-- tags=tc_local_tee_outline
-- permissions=render.style
-- required=render.style
-- groups=duo|范围和配色,width|轮廓和发光

local o = weave.options
local cfg = {
    duo = o.choice("duo", "生效角色", 1, "当前控制|本体和分身"),
    mode = o.choice("mode", "动效", 3, "静态双色|呼吸|旋转|彩虹"),
    a = o.choice("a", "起点色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    b = o.choice("b", "终点色", 3, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    tee = o.choice("tee", "跟随皮肤原色", 2, "开|关"),
    width = o.slider("width", "线宽 (十分之一像素)", 36, 2, 110),
    speed = o.slider("speed", "动画速度 (%)", 100, 0, 400),
    blur = o.slider("blur", "外发光 (%)", 28, 0, 100),
    radius = o.slider("radius", "扩散半径", 54, 20, 160),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local function localTees(fn)
    local c=weave.world.clock()
    if not c[6] then return end
    for conn=0,1 do
        local id=c[4+conn]
        if id>=0 and (cfg.duo==2 or conn==c[6]) then
            local a=weave.world.actor(id)
            if a[1] then fn(a,conn,c) end
        end
    end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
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

local function current(id)
    local phase=time*cfg.speed/100
    local a,b=colors[cfg.a],colors[cfg.b]
    if cfg.tee==1 then
        local c=weave.world.colors(id)
        if c[1] then a,b=c[1]-c[1]%256,c[2]-c[2]%256 end
    elseif cfg.mode==4 then
        a,b=hue(phase*0.2),hue(phase*0.2+0.37)
    end
    local strength=cfg.mode==2 and (0.74+0.26*math.sin(phase*4)) or 1
    local angle=cfg.mode>2 and (phase*2)%6.2831853 or -0.8
    return a,b,strength,angle
end
local function edge(row)
    local a,b,k,angle=current(row[1])
    local opacity=math.floor(k*cfg.alpha*2.55)
    weave.render.outline(row[1],a+opacity,b+opacity,angle,k*cfg.width/10)
end
local function light(row)
    local a,b,k,angle=current(row[1])
    local dx,dy=math.cos(angle)*13,math.sin(angle)*13
    local x,y=row[2],row[3]-4
    local alpha=cfg.blur*cfg.alpha*0.022*k
    glow(x-dx,y-dy,cfg.radius,cfg.radius,a,alpha,18)
    glow(x+dx,y+dy,cfg.radius,cfg.radius,b,alpha,18)
end
weave.on("render.players",function() localTees(edge) end)
weave.on("world.before_players",function() if cfg.blur>0 then localTees(light) paint() end end)
