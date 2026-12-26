-- id=arghena.blink
-- name=Arghena 练习定点移动
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=按住时在地图上预览目标。松开后向已有服务器练习队请求移动至该位置。
-- usage=给「按住预览，松开移动」绑定空闲键。仅限玩家手动进入服务器练习队之后。松开时落点无效、换手或失焦就取消。静态检查不能判断移动门或服务器额外限制。
-- parameters=落点、避开冻结与死亡、辅助线、配色
-- tags=spectator_dock.cpp /tpxy
-- permissions=game.input,game.practice_move,game.bind
-- required=game.input,game.practice_move,game.bind
-- actions=arghena.blink|按住预览，松开移动

local o = weave.options
local cfg = {
    snap = o.choice("snap", "落点", 1, "格中心|鼠标位置"),
    avoid = o.choice("avoid", "避开冻结与死亡", 1, "开|关"),
    line = o.choice("line", "辅助线", 1, "开|关"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.practice_move") then print("等待授权 game.practice_move") return end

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

local active
local function reset() active=nil end
weave.on("session.reset",reset)
weave.on("control.lost",reset)
weave.on("game.binding_lost",reset)
weave.on("game.death",function(id) if id==active then reset() end end)
local function target(id)
    local s=weave.world.status(id)
    if s[4]~=1 or s[2]~=0 or s[3]~=0 or s[10]~=0 then return end
    local p=weave.game.aim_world()
    local info=weave.map.info()
    if not p[1] or not info[1] then return end
    local x,y=p[1],p[2]
    if cfg.snap==1 then x,y=math.floor(x/32)*32+16,math.floor(y/32)*32+16 end
    if x<14 or y<14 or x>=info[1]*32-14 or y>=info[2]*32-14 then return end
    for dx=-14,14,14 do
        for dy=-14,14,14 do
            local tile=weave.map.tile(x+dx,y+dy)
            if not tile[1] or weave.map.solid(x+dx,y+dy) then return end
            if cfg.avoid==1 then
                for i=1,3,2 do
                    if tile[i]==2 or tile[i]==9 or tile[i]==12 or tile[i]==144 then return end
                end
            end
        end
    end
    return x,y
end
weave.on("game.binding",function(key,down)
    if key~="arghena.blink" then return end
    local id=weave.game.local_id()
    if down then
        active=id>=0 and weave.world.status(id)[4]==1 and id or nil
    elseif active then
        local old=active
        reset()
        if old~=id then return end
        local x,y=target(id)
        if x then weave.game.practice_move(id,x,y) end
    end
end)
weave.on("world.after_foreground",function()
    if not active or active~=weave.game.local_id() then reset() return end
    local x,y=target(active)
    if not x then return end
    local c=colors[cfg.color]
    local a=weave.world.actor(active)
    if a[1] and cfg.line==1 then stroke(a[2],a[3],x,y,1.4,c+123) end
    ring(x,y,14,2,c+228,28)
    quad(x,y,4,4,0.785,c+235)
    flush()
end)
