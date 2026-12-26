-- id=tater.ghost
-- name=Tater 快照残影
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=将服务器快照位置与当前渲染位置叠放，可使用圆圈或已加载皮肤。可选择强调服务器位置。
-- usage=仅在强调服务器位置时需要允许 render.style。只比较画面与可见快照，不改变原版预测。
-- parameters=角色范围、残影外形、强调位置、冻结时、残影不透明度 (%)、位移连线、配色
-- tags=tc_show_others_ghosts
-- permissions=render.style
-- needs=swap|render.style

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    shape = o.choice("shape", "残影外形", 1, "角色|圆圈"),
    swap = o.choice("swap", "强调位置", 1, "当前画面|服务器位置"),
    hide = o.choice("hide", "冻结时", 1, "保留|隐藏"),
    alpha = o.slider("alpha", "残影不透明度 (%)", 42, 4, 94),
    line = o.choice("line", "位移连线", 2, "开|关"),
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
local function ring(x, y, r, size, color, n)
    local ax, ay = x + r, y
    for i = 1, n do
        local t = i * 6.2831853 / n
        local bx, by = x + math.cos(t) * r, y + math.sin(t) * r
        stroke(ax, ay, bx, by, size, color)
        ax, ay = bx, by
    end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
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

local function show(id,a,i,c)
    local p = weave.world.status(id)
    if p[1] ~= 1 or cfg.hide == 2 and frozen(a,i,c[1]) then return end
    if (a[i+1]-p[5])^2+(a[i+2]-p[6])^2 < 1 then return end
    local swap = cfg.swap == 2 and weave.allowed("render.style")
    local alpha = if swap then 1 else cfg.alpha/100
    local col = colors[cfg.color]+math.floor(alpha*255)
    if cfg.line == 1 then stroke(a[i+1],a[i+2],p[5],p[6],1.2,col) end
    if cfg.shape == 1 then
        weave.draw.tee(id,p[5],p[6],64,math.cos(a[i+5]),math.sin(a[i+5]),0,alpha)
    else ring(p[5],p[6],15,2,col,20) end
end
if weave.allowed("render.style") then
    local function fade(id,a,i,c)
        if cfg.hide == 2 and frozen(a,i,c[1]) then return end
        local p = weave.world.status(id)
        if p[1] == 1 and (a[i+1]-p[5])^2+(a[i+2]-p[6])^2 >= 1 then weave.render.set(id,"opacity",cfg.alpha/100) end
    end
    weave.on("render.players",function() if cfg.swap == 2 then each(fade) end end)
end
weave.on("world.before_players",function() each(show) flush() end)
