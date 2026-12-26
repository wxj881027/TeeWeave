-- id=exora.pickups
-- name=Exora 拾取物光晕
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=按种类给爱心、护甲、武器和忍者道具增加呼吸光与上升星点。
-- usage=只装饰当前可见的快照物件，最多 128 件。光晕或星点可以单独调为零。
-- parameters=爱心、护甲、武器、忍者、着色、配色、光晕半径、星点数、浮动速度 (%)、不透明度 (%)
-- tags=xc_items_glow
-- groups=health|道具类型,tint|光晕与星点

local o = weave.options
local cfg = {
    health = o.choice("health", "爱心", 1, "开|关"),
    armor = o.choice("armor", "护甲", 1, "开|关"),
    weapons = o.choice("weapons", "武器", 1, "开|关"),
    ninja = o.choice("ninja", "忍者", 1, "开|关"),
    tint = o.choice("tint", "着色", 1, "按道具|自选|彩虹"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    radius = o.slider("radius", "光晕半径", 33, 0, 96),
    stars = o.slider("stars", "星点数", 4, 0, 12),
    rate = o.slider("rate", "浮动速度 (%)", 85, 0, 220),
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
local palette={0xFF537100,0x86C8FF00,0xFFE07900,0xBF8CFF00}
weave.on("world.before_players",function()
    local list=weave.world.objects(3)
    local r=weave.world.bounds()
    if not r[1] then return end
    local t=time*cfg.rate*0.01
    local draw=0
    for i=1,#list,5 do
        local id,x,y,kind=list[i],list[i+1],list[i+2],list[i+3]
        if x<r[1]-96 or x>r[3]+96 or y<r[2]-96 or y>r[4]+96 then continue end
        local mode=if kind==0 then cfg.health elseif kind==2 then cfg.weapons elseif kind==3 then cfg.ninja else cfg.armor
        if mode==2 then continue end
        if draw>=128 then break end
        draw+=1
        local base=if kind>3 then palette[2] else palette[kind+1] or palette[3]
        local c=if cfg.tint==1 then base elseif cfg.tint==2 then colors[cfg.color] else hue(t*0.18+id*0.14)
        local pulse=0.8+math.sin(t*3+id*1.2)*0.2
        local radius=cfg.radius*pulse
        if radius>0 then glow(x,y,radius,radius,c,cfg.alpha*pulse*1.75,16) end
        for n=1,cfg.stars do
            local f=(t*0.62+n*0.618+id*0.196)%1
            local px,py=x+math.sin(n*5.1+id+f*1.8)*18,y+9-f*41
            local u=math.sin(f*math.pi)
            local col=c+math.floor(u*cfg.alpha*2.55)
            quad(px,py,1.35,6*u,0,col)
            quad(px,py,4*u,1.25,0,col)
        end
    end
    paint()
    flush()
end)
