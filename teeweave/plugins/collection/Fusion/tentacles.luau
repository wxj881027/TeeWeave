-- id=fusion.tentacles
-- name=Fusion 随动触须
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=触须在静止时缓慢摆动，移动时向身后聚拢，出钩时其中一根延伸到钩尖。
-- usage=隐藏原绳需要额外授权，未授权时保留原绳。
-- parameters=生效角色、触须数量、长度、根部宽度、移动摆速 (%)、静止摆速 (%)、钩索联动、不透明度 (%)、配色
-- tags=fc_tentacles
-- permissions=render.style

local o = weave.options
local cfg = {
    duo = o.choice("duo", "生效角色", 1, "当前控制|本体和分身"),
    count = o.slider("count", "触须数量", 6, 1, 16),
    length = o.slider("length", "长度", 86, 22, 360),
    width = o.slider("width", "根部宽度", 8, 2, 18),
    speed = o.slider("speed", "移动摆速 (%)", 100, 10, 320),
    idle = o.slider("idle", "静止摆速 (%)", 70, 10, 260),
    hook = o.choice("hook", "钩索联动", 1, "延伸|延伸并隐藏原绳|关闭"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local function hide(a)
    if a[11]>0 and cfg.hook==2 then weave.render.set(a[1],"hook",0) end
end
if weave.allowed("render.style") then weave.on("render.players",function() localTees(hide) end) end
local function tentacles(a)
    local speed=math.sqrt(a[4]^2+a[5]^2)
    local mix=math.clamp(speed/13,0,1)
    local phase=time*0.037*(cfg.idle*(1-mix)+cfg.speed*mix)
    local alpha=math.floor(cfg.alpha*2.55)
    local color=colors[cfg.color]
    for i=1,cfg.count do
        local base=i*6.283185307/cfg.count+phase*0.07
        local arc=base+math.sin(phase+i*2.27)*0.43
        local angle=math.atan2(-a[5],-a[4])
        arc+=math.atan2(math.sin(angle-arc),math.cos(angle-arc))*mix*0.83
        local x,y=a[2],a[3]
        local ex,ey=x+math.cos(arc)*cfg.length,y+math.sin(arc)*cfg.length
        local hooked=i==1 and a[11]>0 and cfg.hook~=3
        if hooked then ex,ey=a[12],a[13] arc=math.atan2(ey-y,ex-x) end
        local px,py=x,y
        local ax,ay,bx,by=x,y,x,y
        for j=1,20 do
            local t=j/20
            local offset=(if hooked then math.sin(t*math.pi)*9 else 22*math.sqrt(t))*math.sin(phase+i+t*7.72)
            local ux=x+(ex-x)*t-math.sin(arc)*offset
            local uy=y+(ey-y)*t+math.cos(arc)*offset
            local angle=math.atan2(uy-py,ux-px)
            local width=cfg.width*(1-t*0.95)*0.65
            local nx,ny=-math.sin(angle)*width,math.cos(angle)*width
            surface(ax,ay,0x15122D00+alpha,ux+nx,uy+ny,0x281D3A00+alpha,ux-nx,uy-ny,color+alpha,bx,by,color+alpha)
            if j%3==0 then quad(ux,uy,width,width,angle,color+alpha) end
            ax,ay,bx,by=ux+nx,uy+ny,ux-nx,uy-ny
            px,py=ux,uy
        end
    end
end
weave.on("world.before_players",function() localTees(tentacles) paint() flush() end)
