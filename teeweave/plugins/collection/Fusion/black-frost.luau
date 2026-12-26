-- id=fusion.black-frost
-- name=Fusion 黑霜碎晶
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=深色晶片在身边交错公转，快速移动时向后偏移。可设置常驻或只在冻结时出现。
-- usage=选择常驻或仅冻结时显示，可分别设置角色范围、晶片数量、速度和发光。
-- parameters=生效角色、时机、晶片数量、尺寸 (%)、轨道速度 (%)、冰尘、蓝色辉光 (%)、不透明度 (%)、配色
-- tags=fc_black_frost_enabled

local o = weave.options
local cfg = {
    duo = o.choice("duo", "生效角色", 1, "当前控制|本体和分身"),
    when = o.choice("when", "时机", 1, "常驻|冻结时"),
    n = o.slider("n", "晶片数量", 8, 2, 20),
    size = o.slider("size", "尺寸 (%)", 100, 45, 195),
    speed = o.slider("speed", "轨道速度 (%)", 100, 10, 270),
    particles = o.slider("particles", "冰尘", 20, 0, 42),
    glow = o.slider("glow", "蓝色辉光 (%)", 85, 0, 160),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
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
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end

local front=false
local function frost(a,conn,c)
    if cfg.when==2 and not frozen(a,1,c[1]) then return end
    local phase=time*cfg.speed*0.017+conn*2.5
    local x,y=a[2]-math.clamp(a[4]*0.68,-18,18),a[3]
    local edge=colors[cfg.color]
    if not front then
        glow(x,y,55,48,edge,cfg.glow*0.62,36)
        for k=1,cfg.particles do
            local u=(time*0.53+k*0.356)%1
            local px=x+math.sin(k*0.83+phase*0.51)*42
            quad(px,y+32-72*u,2.5,2.5,phase+k,edge+math.floor(cfg.alpha*2.55*math.sin(math.pi*u)))
        end
    end
    for i=1,cfg.n do
        local t=i*6.2831853/cfg.n+phase*(1+0.18*math.sin(i*791.4))
        local depth=math.sin(t+i*0.64)
        if (depth>=0)~=front then continue end
        local r=34+5*math.sin(t*2+i*2.3)
        local px=x+math.cos(t)*r
        local py=y+math.sin(t)*r*0.77+math.sin(t*3+i*5.3)*6
        local sz=cfg.size/100*(0.84+0.26*depth)
        local vx,vy=math.sin(t+0.6)*sz,math.cos(t+0.6)*sz
        local ax,ay=px-vx*9,py+vy*9
        local bx,by=px+vx*7,py-vy*7
        local alpha=math.floor(2.55*cfg.alpha*(if front then 1 else 0.82))
        glow(px,py,10*sz,11*sz,edge,cfg.glow*0.88,10)
        surface(ax,ay,edge+alpha,px+vy*3,py+vx*3,0x18213700+alpha,bx,by,0x07162B00+alpha,px-vy*4,py-vx*4,0x35648700+alpha)
        surface(ax,ay,0xE6FAFF00+alpha,px+vy*1.1,py+vx*1.1,edge+alpha,bx,by,edge+64,px,py,edge+60)
    end
end
weave.on("world.before_players",function() front=false localTees(frost) paint() flush() end)
weave.on("world.after_players",function() front=true localTees(frost) paint() end)
