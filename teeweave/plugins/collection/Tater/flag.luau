-- id=tater.flag
-- name=Tater 随身旗帜
-- version=1.1.0
-- default=0
-- category=外观
-- description=在角色身后绘制随速度飘动的本地旗帜，支持红、蓝两队和按跑图队伍着色。
-- usage=选择显示旗帜的角色，再选择红队、蓝队或按跑图队伍着色。可调整尺寸和飘动幅度。
-- parameters=角色范围、旗色、大小 (%)、摆动 (%)
-- tags=tc_fake_ctf_flags

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    side = o.choice("side", "旗色", 1, "红色|蓝色|跟随队伍"),
    size = o.slider("size", "大小 (%)", 92, 30, 180),
    wave = o.slider("wave", "摆动 (%)", 70, 0, 160),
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
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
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

local function draw(id,a,i)
    local s = cfg.size/100
    local dir = if a[i+6] == -1 then 1 else -1
    local x,y = a[i+1]+dir*10*s,a[i+2]+4
    local rgb = if cfg.side == 1 then 0xFF495900 elseif cfg.side == 2 then 0x469CFF00 else hue(a[i+14]*0.117)
    stroke(x,y,x+dir*6*s,y-64*s,3*s,0x381E29FF)
    quad(x+dir*6*s,y-64*s,5*s,5*s,0.785,0xF6D481FF)
    for j = 1,14 do
        local v = j/14
        local swing = math.sin(time*6-v*4+id)*v*cfg.wave*0.056
        local size = (21-math.max(0,v-0.6)*20)*s
        local px,py = x+dir*(6+2*j)*s,y-(50+swing)*s
        quad(px,py,2.5*s,size,0,rgb+242)
        quad(px,py-size*0.45,2.5*s,2*s,0,0xFFFFFF88)
    end
end
weave.on("world.before_players",function() each(draw) flush() end)
