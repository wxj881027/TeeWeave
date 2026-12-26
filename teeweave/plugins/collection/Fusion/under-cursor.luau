-- id=fusion.under-cursor
-- name=Fusion 指向格描边
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=给准星指向的地图格加边框。可以只标实体、特别标出危险格、填充或加柔光。
-- usage=标记世界格坐标，缩放和动态镜头沿用游戏内的瞄准点。
-- parameters=标记格子、边线粗细、填充 (%)、发光 (%)、危险格用红色、配色、不透明度 (%)
-- tags=fc_outline_under_cursor
-- permissions=game.input
-- required=game.input

local o = weave.options
local cfg = {
    what = o.choice("what", "标记格子", 1, "仅非空|所有格|仅碰撞|仅危险格"),
    width = o.slider("width", "边线粗细", 2, 1, 8),
    fill = o.slider("fill", "填充 (%)", 8, 0, 90),
    glow = o.slider("glow", "发光 (%)", 35, 0, 100),
    risk = o.choice("risk", "危险格用红色", 1, "开|关"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end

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
local function box(x,y,r,w,c)
    quad(x, y - r, 2*r + w, w, 0, c)
    quad(x, y + r, 2*r + w, w, 0, c)
    quad(x - r, y, w, 2*r - w, 0, c)
    quad(x + r, y, w, 2*r - w, 0, c)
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

local dangerous={[2]=true,[9]=true,[12]=true,[144]=true}
weave.on("world.after_foreground",function()
    local pos=weave.game.aim_world()
    local info=weave.map.info()
    if not pos[1] or not info[1] then return end
    local x,y=math.floor(pos[1]/32),math.floor(pos[2]/32)
    if x<0 or y<0 or x>=info[1] or y>=info[2] then return end
    local a,b=weave.map.region(x,y,1,1,0)[1],weave.map.region(x,y,1,1,1)[1]
    if not a or not b then return end
    local g,f=a%256,bit32.extract(a,8,8)
    local danger=dangerous[g] or dangerous[f] or dangerous[b%256]
    if cfg.what==1 and a==0 and b==0 or cfg.what==3 and g~=1 and g~=3 or cfg.what==4 and not danger then return end
    local ink=cfg.risk==1 and danger and 0xFF395A00 or colors[cfg.color]
    x,y=x*32+16,y*32+16
    if cfg.glow>0 then glow(x,y,38,38,ink,cfg.glow*1.6,20) paint() end
    if cfg.fill>0 then quad(x,y,32,32,0,ink+math.floor(cfg.fill*2.55)) end
    box(x,y,16,cfg.width,ink+math.floor(cfg.alpha*2.55))
    flush()
end)
