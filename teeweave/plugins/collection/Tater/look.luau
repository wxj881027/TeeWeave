-- id=tater.look
-- name=Tater 武器与角色外观
-- version=2.0.0
-- default=0
-- category=外观
-- description=按角色调整武器贴图、锤子位置、冻结时的武士刀、武器与钩的颜色、角色大小和脚部颜色。
-- usage=前三项默认开启，变色、迷你角色和纯色脚部默认关闭。冻结武士刀优先于手枪贴图。武器变色优先于手枪色，纯色脚部优先于角色变色。碰撞范围不变。
-- parameters=开启统一手枪外观、角色范围、类型着色、开启锤子跟随瞄准、距角色中心、挥锤时、开启冻结武士刀、闪光、开启武器与钩变色、钩链和钩头、武器、角色、变色模式、速度 (%)、开启迷你角色、角色大小 (%)、开启纯色脚部、亮度 (%)
-- tags=tc_render_weapons_as_gun tc_hammer_rotates_with_cursor tc_frozen_katana tc_rainbow_tees tc_tiny_tees tc_white_feet 统一手枪外观 锤子跟随瞄准 冻结武士刀 武器与钩变色 迷你角色 纯色脚部 tater.gun tater.hammer-aim tater.katana tater.rainbow tater.tiny tater.white-feet
-- permissions=render.style
-- required=render.style
-- groups=gun_on|统一手枪外观,hammer_on|锤子跟随瞄准,blade_on|冻结武士刀,cycle_on|武器与钩变色,tiny_on|迷你角色,feet_on|纯色脚部
-- conflicts=tater.gun,tater.hammer-aim,tater.katana,tater.rainbow,tater.tiny,tater.white-feet
-- imports=tater.gun|scope|gun_scope,tater.gun|tint|gun_tint,tater.hammer-aim|scope|hammer_scope,tater.hammer-aim|distance|hammer_distance,tater.hammer-aim|keep|hammer_keep,tater.katana|scope|blade_scope,tater.katana|spark|blade_spark,tater.rainbow|scope|cycle_scope,tater.rainbow|hook|cycle_hook,tater.rainbow|weapon|cycle_weapon,tater.rainbow|tee|cycle_tee,tater.rainbow|mode|cycle_mode,tater.rainbow|speed|cycle_speed,tater.tiny|scope|tiny_scope,tater.tiny|size|tiny_size,tater.white-feet|scope|feet_scope,tater.white-feet|shade|feet_shade

local o = weave.options
local cfg = {
    gun_on = o.choice("gun_on", "开启统一手枪外观", 1, "开|关"),
    gun_scope = o.choice("gun_scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    gun_tint = o.choice("gun_tint", "类型着色", 1, "开|关"),
    hammer_on = o.choice("hammer_on", "开启锤子跟随瞄准", 1, "开|关"),
    hammer_scope = o.choice("hammer_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    hammer_distance = o.slider("hammer_distance", "距角色中心", 32, 8, 64),
    hammer_keep = o.choice("hammer_keep", "挥锤时", 1, "显示原动作|始终跟随"),
    blade_on = o.choice("blade_on", "开启冻结武士刀", 1, "开|关"),
    blade_scope = o.choice("blade_scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    blade_spark = o.choice("blade_spark", "闪光", 1, "保留|关闭"),
    cycle_on = o.choice("cycle_on", "开启武器与钩变色", 2, "开|关"),
    cycle_scope = o.choice("cycle_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    cycle_hook = o.choice("cycle_hook", "钩链和钩头", 1, "开|关"),
    cycle_weapon = o.choice("cycle_weapon", "武器", 1, "开|关"),
    cycle_tee = o.choice("cycle_tee", "角色", 2, "开|关"),
    cycle_mode = o.choice("cycle_mode", "变色模式", 1, "彩虹|脉动|暗色|随机"),
    cycle_speed = o.slider("cycle_speed", "速度 (%)", 100, 0, 500),
    tiny_on = o.choice("tiny_on", "开启迷你角色", 2, "开|关"),
    tiny_scope = o.choice("tiny_scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    tiny_size = o.slider("tiny_size", "角色大小 (%)", 62, 20, 100),
    feet_on = o.choice("feet_on", "开启纯色脚部", 2, "开|关"),
    feet_scope = o.choice("feet_scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    feet_shade = o.slider("feet_shade", "亮度 (%)", 100, 15, 100),
}
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local gun, hammer, blade, cycle, tiny, feet = {}, {}, {}, {}, {}, {}
local groups = {gun = gun, hammer = hammer, blade = blade, cycle = cycle, tiny = tiny, feet = feet}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)

local time = 0
local set = weave.render.set
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function applies(settings, id, selected, own)
    if settings.on ~= 1 then return false end
    if settings.scope == 1 then return id == selected end
    return settings.scope == 3 or settings.scope == 2 and own or settings.scope == 4 and not own
end
local function each(style)
    local any, all = false, false
    for _, setting in pairs(groups) do
        if setting.on == 1 then
            any = true
            if setting.scope ~= 1 then all = true break end
        end
    end
    if not any then return end
    local c = weave.world.clock()
    if not c[1] then return end
    local selected = weave.game.local_id()
    if all then
        local a = weave.world.actors()
        for i = 1, #a, 18 do
            local id = a[i]
            style(id, a, i, c, selected, id == c[4] or id == c[5])
        end
    else
        local a = weave.world.actor(selected)
        if a[1] then style(selected, a, 1, c, selected, true) end
    end
end
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end
local function swing(id,a,i,c)
    if a[i+7] ~= 0 or (hammer.keep == 1 and c[1] - a[i+8] < c[2]*0.23) then return end
    local dx,dy = math.cos(a[i+5]),math.sin(a[i+5])
    if id == c[4+c[6]] then dx,dy = aim(a[i+5]) end
    local angle = math.atan2(dy,dx)
    if dx < 0 then angle -= math.pi end
    set(id,"rotation",angle)
    set(id,"weapon_x",dx*hammer.distance - (if dx < 0 then -4 else 4))
    set(id,"weapon_y",dy*hammer.distance)
end
local function solidFeet(id)
    local level = math.floor(feet.shade*255/100)
    set(id,"feet",level*0x1010100+255)
end
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local palettes = {[2]=0xFFB750FF,[3]=0xFF645FFF,[4]=0x68CBFFFF}
local function rainbow(id, solid)
    local t = time*cycle.speed/400+id*0.15
    if cycle.mode == 4 then t = (math.sin(math.floor(t*8)*472.1)*200.53)%1 end
    local rgb = hue(t)
    if cycle.mode == 2 or cycle.mode == 3 then
        local light = if cycle.mode == 2 then 0.72+0.28*math.sin(t*12.56) else 0.36
        rgb = math.floor(bit32.extract(rgb,24,8)*light)*16777216 + math.floor(bit32.extract(rgb,16,8)*light)*65536 + math.floor(bit32.extract(rgb,8,8)*light)*256
    end
    if cycle.weapon == 1 then set(id,"weapon",rgb+255) end
    if cycle.hook == 1 then set(id,"hook",rgb+255) end
    if cycle.tee == 1 then set(id,"body",rgb+255) if not solid then set(id,"feet",rgb+255) end end
end

local function apply(id, a, i, c, selected, own)
    local rainbowOn = applies(cycle, id, selected, own)
    local solid = applies(feet, id, selected, own)
    if applies(blade, id, selected, own) and frozen(a, i, c[1]) then
        set(id, "visible_weapon", 1)
        set(id, "sprite", 5)
        if blade.spark == 2 then set(id, "sparkle", 0) end
    elseif a[i + 7] == 0 and applies(hammer, id, selected, own) then
        swing(id, a, i, c)
    elseif applies(gun, id, selected, own) then
        local tint = palettes[a[i + 7]]
        if tint then
            set(id, "sprite", 1)
            if gun.tint == 1 and not (rainbowOn and cycle.weapon == 1) then set(id, "weapon", tint) end
        end
    end
    if rainbowOn then rainbow(id, solid) end
    if solid then solidFeet(id) end
    if applies(tiny, id, selected, own) then set(id, "size", 64 * tiny.size / 100) end
end
weave.on("render.players", function() each(apply) end)
