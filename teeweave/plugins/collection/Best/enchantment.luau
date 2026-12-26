-- id=best.enchantment
-- name=Best 角色流光
-- version=1.1.0
-- default=0
-- category=外观
-- description=在角色和持有武器的位置绘制移动光纹。皮肤与武器可分别开启，只影响本地画面。
-- usage=按角色和武器的几何范围绘制，不读取原版纹理像素。自定义皮肤和武器动画可能与光纹错开。
-- parameters=角色范围、角色光纹、武器光纹、图案、密度、纹路角度、纹路宽度 (%)、流速 (%)、不透明度 (%)、光晕强度 (%)、配色
-- tags=bc_enchantment
-- groups=scope|角色和武器,pattern|光纹样式,alpha|亮度和颜色

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    body = o.choice("body", "角色光纹", 1, "开|关"),
    weapon = o.choice("weapon", "武器光纹", 1, "开|关"),
    pattern = o.choice("pattern", "图案", 1, "交错|条纹|波纹|星点"),
    density = o.slider("density", "密度", 2, 1, 4),
    angle = o.slider("angle", "纹路角度", 35, 0, 180),
    size = o.slider("size", "纹路宽度 (%)", 100, 50, 180),
    speed = o.slider("speed", "流速 (%)", 100, 0, 200),
    alpha = o.slider("alpha", "不透明度 (%)", 67, 0, 100),
    blur = o.slider("blur", "光晕强度 (%)", 30, 0, 100),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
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

local function shimmer(x,y,rx,ry,base)
    local a,t = math.rad(cfg.angle),time*cfg.speed/100
    local nx,ny = math.cos(a),math.sin(a)
    local ca,sa = math.cos(base),math.sin(base)
    local function project(u,v)
        local q,r = (u*nx-v*ny)*rx,(u*ny+v*nx)*ry
        return x+ca*q-sa*r,y+sa*q+ca*r
    end
    local power = cfg.alpha*2.55
    local rgb,w = colors[cfg.color],cfg.size*0.018
    local n = cfg.density*2
    for i = 1,n do
        local u = (2*i/n+t*0.8)%2-1
        local half = math.sqrt(math.max(0,1-u*u))
        local alpha = math.floor(power*half)
        if cfg.pattern == 4 then
            local px,py = project(u,math.sin(i*6.95+t*2)*half)
            quad(px,py,w*3,w*0.74,base,rgb+alpha)
            quad(px,py,w*0.74,w*3,base,rgb+alpha)
        elseif cfg.pattern == 3 then
            local ax,ay = project(u,-half)
            for j = 1,7 do
                local f = j/7
                local bx,by = project(u+math.sin(f*8+t)*0.1*math.sin(f*math.pi),half*(2*f-1))
                stroke(ax,ay,bx,by,w,rgb+alpha)
                ax,ay = bx,by
            end
        else
            local x1,y1 = project(u,-half)
            local x2,y2 = project(u,half)
            if cfg.blur > 0 then stroke(x1,y1,x2,y2,w*3,rgb+math.floor(alpha*cfg.blur/300)) end
            stroke(x1,y1,x2,y2,w,rgb+alpha)
            if cfg.pattern == 1 then
                x1,y1 = project(-half,u)
                x2,y2 = project(half,u)
                stroke(x1,y1,x2,y2,w*0.64,rgb+math.floor(alpha*0.62))
            end
        end
    end
end
local function draw(_,a,i)
    local x,y,angle = a[i+1],a[i+2],a[i+5]
    if cfg.body == 1 then shimmer(x,y,16,16,0) end
    if cfg.weapon == 1 then
        if a[i+7] == 0 then
            shimmer(x+(if math.cos(angle) > 0 then 24 else -24),y-24,16,8,0.7)
        else
            shimmer(x+math.cos(angle)*34,y+math.sin(angle)*34,20,6,angle)
        end
    end
end
weave.on("world.after_players",function() each(draw) flush() end)
