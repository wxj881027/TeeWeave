-- id=tater.volleyball
-- name=Tater 排球外观
-- version=1.1.0
-- default=0
-- category=外观
-- description=在排球地图将冻结角色换成随速度旋转的分色排球，可选全部地图开启。
-- usage=默认在排球地图生效，选择全部地图可取消地图限制。角色冻结时显示排球，解冻后恢复原外观。
-- parameters=适用地图、球半径、球色
-- tags=tc_volleyball_better_ball
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    map = o.choice("map", "适用地图", 1, "排球地图|全部地图"),
    size = o.slider("size", "球半径", 19, 12, 34),
    color = o.choice("color", "球色", 1, "蓝黄|橙白|青紫"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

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
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end

local rotation,balls = {},{}
local tint = {{0x4275FAFF,0xFDE564FF},{0xFF8162FF,0xFFF4DCFF},{0x39D5D8FF,0xA88AF7FF}}
weave.on("session.reset",function() table.clear(rotation) table.clear(balls) end)
weave.on("render.players",function()
    table.clear(balls)
    if cfg.map == 1 then
        local s = string.lower(weave.game.map_name().." "..weave.game.mode())
        if not string.find(s,"volley",1,true) and not string.find(s,"排球",1,true) then return end
    end
    local a,c = weave.world.actors(),weave.world.clock()
    for i = 1,#a,18 do
        if not frozen(a,i,c[1]) then continue end
        local id,x,y = a[i],a[i+1],a[i+2]
        local r = rotation[id] or {x,0}
        r[2] = (r[2]+(x-r[1])/cfg.size)%6.283185
        r[1] = x
        rotation[id] = r
        balls[id] = {x,y,r[2]}
        weave.render.set(id,"opacity",0)
    end
end)
weave.on("world.after_players",function()
    for _,p in pairs(balls) do
        local x,y,r = p[1],p[2],cfg.size
        for j = 1,48 do
            local a = j*math.pi/24+p[3]
            local col = tint[cfg.color][math.floor((j-1)/8)%2+1]
            stroke(x,y,x+math.cos(a)*r,y+math.sin(a)*r,r*0.16,col)
        end
        ring(x,y,r,2,0x241A39FF,30)
        for j = 1,6 do
            local a = j*math.pi/3+p[3]
            stroke(x,y,x+math.cos(a)*r,y+math.sin(a)*r,1.5,0x3D3453CC)
        end
        quad(x-r*0.3,y-r*0.4,r*0.42,r*0.2,-0.6,0xFFFFFFCE)
    end
    flush()
end)
