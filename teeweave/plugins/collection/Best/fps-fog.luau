-- id=best.fps-fog
-- name=Best 限制远处绘制
-- version=1.1.0
-- default=0
-- category=画面与声音
-- description=只提交镜头周围的原版角色、物件、粒子或瓦片。按地图格数或当前视野比例控制范围，缩放不变。
-- usage=范围外的物件可能消失。各组件会保留必要的边缘余量，参考框只显示基准范围。地图选项只影响主视角的原版缓冲瓦片，默认保留整张可见地图。其他插件的绘制、玩家名字与碰撞保持原状。
-- parameters=计算方式、半径（格）、视野比例 (%)、角色和钩索、武器与拾取物、粒子、瓦片缓冲区、绘制参考框、配色、不透明度 (%)
-- tags=bc_optimizer_fps_fog
-- permissions=render.filter
-- required=render.filter
-- groups=mode|可见范围,players|绘制对象,outline|参考框

local o = weave.options
local cfg = {
    mode = o.choice("mode", "计算方式", 2, "地图格数|视野比例"),
    radius = o.slider("radius", "半径（格）", 40, 5, 300),
    percent = o.slider("percent", "视野比例 (%)", 70, 10, 100),
    players = o.choice("players", "角色和钩索", 1, "限制距离|完整"),
    items = o.choice("items", "武器与拾取物", 1, "限制距离|完整"),
    particles = o.choice("particles", "粒子", 1, "限制距离|完整"),
    tiles = o.choice("tiles", "瓦片缓冲区", 2, "限制距离|完整"),
    outline = o.choice("outline", "绘制参考框", 2, "显示|隐藏"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.filter") then print("等待授权 render.filter") return end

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
local groups = {"players","items","particles","tiles"}
weave.on("render.filters",function()
    local limit=if cfg.mode==1 then cfg.radius*32 else cfg.percent/100
    for _,name in ipairs(groups) do
        if cfg[name]==1 then weave.render.range(name,cfg.mode-1,limit) end
    end
end)
weave.on("world.after_foreground",function()
    if cfg.outline~=1 then return end
    local r=weave.world.bounds()
    if not r[1] then return end
    local x,y=(r[1]+r[3])/2,(r[2]+r[4])/2
    local w,h=(r[3]-r[1])*.5,(r[4]-r[2])*.5
    if cfg.mode==1 then
        w,h=math.min(w,cfg.radius*32),math.min(h,cfg.radius*32)
    else
        w,h=w*cfg.percent/100,h*cfg.percent/100
    end
    local c=colors[cfg.color]+math.floor(cfg.alpha*2.55)
    stroke(x-w,y-h,x+w,y-h,1.5,c)
    stroke(x+w,y-h,x+w,y+h,1.5,c)
    stroke(x+w,y+h,x-w,y+h,1.5,c)
    stroke(x-w,y+h,x-w,y-h,1.5,c)
    flush()
end)
