-- id=tater.hammer-aim
-- name=Tater 锤子跟随瞄准
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 锤子朝向随鼠标或其他角色的瞄准方向转动，可保留原版挥锤动作。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    distance = o.slider("distance", "距角色中心", 32, 8, 64),
    keep = o.choice("keep", "挥锤时", 1, "显示原动作|始终跟随"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local set = weave.render.set
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local row = weave.world.actor(weave.game.local_id())
        if row[1] then fn(row[1],row,1,clock) end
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
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end
local function style(id,a,i,c)
    if a[i+7] ~= 0 or (cfg.keep == 1 and c[1] - a[i+8] < c[2]*0.23) then return end
    local dx,dy = math.cos(a[i+5]),math.sin(a[i+5])
    if id == c[4+c[6]] then dx,dy = aim(a[i+5]) end
    local angle = math.atan2(dy,dx)
    if dx < 0 then angle -= math.pi end
    set(id,"rotation",angle)
    set(id,"weapon_x",dx*cfg.distance - (if dx < 0 then -4 else 4))
    set(id,"weapon_y",dy*cfg.distance)
end
weave.on("render.players", function() each(style) end)
