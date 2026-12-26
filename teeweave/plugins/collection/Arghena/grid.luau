-- id=arghena.grid
-- name=Arghena 地图碰撞网格
-- version=1.1.0
-- default=0
-- category=地图
-- description=按 32 个世界单位对齐瓷砖，支持粗分区、范围半径和边界线。
-- usage=先选择围绕角色或覆盖视野。前者可调附近格数，粗线间隔控制每隔几格画一条粗线。
-- parameters=绘制范围、附近格数、粗线间隔、边线宽度 (十分之一)、不透明度 (%)、配色
-- tags=tc_f3_tile_grid

local o = weave.options
local cfg = {
    zone = o.choice("zone", "绘制范围", 1, "角色周围|视野"),
    radius = o.slider("radius", "附近格数", 7, 1, 40),
    step = o.slider("step", "粗线间隔", 5, 1, 32),
    width = o.slider("width", "边线宽度 (十分之一)", 9, 1, 35),
    alpha = o.slider("alpha", "不透明度 (%)", 32, 2, 100),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

weave.on("world.after_foreground",function()
    local r,m = weave.world.bounds(),weave.map.info()
    if not r[1] or not m[1] then return end
    local x,y,l,b = math.floor(r[1]/32),math.floor(r[2]/32),math.ceil(r[3]/32),math.ceil(r[4]/32)
    if cfg.zone == 1 then
        local me = weave.world.actor(weave.game.local_id())
        if not me[1] then return end
        local cx,cy = math.floor(me[2]/32),math.floor(me[3]/32)
        x,y = math.max(x,cx-cfg.radius),math.max(y,cy-cfg.radius)
        l,b = math.min(l,cx+cfg.radius+1),math.min(b,cy+cfg.radius+1)
    end
    x,y,l,b = math.max(x,0),math.max(y,0),math.min(l,m[1]),math.min(b,m[2])
    if l<=x or b<=y then return end
    local stride = math.max(1,math.ceil(math.max(l-x,b-y)/256))
    local c = colors[cfg.color]+math.floor(cfg.alpha*2.55)
    for i=math.ceil(x/stride)*stride,l,stride do
        quad(i*32,(b+y)*16,cfg.width*(if i%cfg.step==0 then 0.21 else 0.1),(b-y)*32,0,c)
    end
    for i=math.ceil(y/stride)*stride,b,stride do
        quad((l+x)*16,i*32,(l-x)*32,cfg.width*(if i%cfg.step==0 then 0.21 else 0.1),0,c)
    end
    flush()
end)
