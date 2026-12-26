-- id=qm.weapon-motion
-- name=Qm 换枪与装填动画
-- version=2.0.0
-- default=0
-- category=外观
-- description=切换武器时滑入并旋转，霰弹、榴弹和激光开火后按概率翻转。两种动画重叠时合并位移和角度。
-- usage=可分别设置作用角色、动画时长和方向。要每次开火都翻转，将翻转概率设为 100%。仅影响本机显示，不改变实际换枪和装填时间。
-- parameters=开启换枪动画、角色范围、动画时长 (ms)、滑入距离、旋转角度、缓动、开启装填翻转、触发概率 (%)、时长 (ms)、旋转方向
-- tags=qm_weapon_switch_anim qm_weapon_reload_anim 换枪动画 装填翻转 qm.weapon-switch qm.reload-flip
-- permissions=render.style
-- required=render.style
-- groups=swap_on|换枪动画,flip_on|装填翻转
-- conflicts=qm.weapon-switch,qm.reload-flip
-- imports=qm.weapon-switch|scope|swap_scope,qm.weapon-switch|duration|swap_duration,qm.weapon-switch|slide|swap_slide,qm.weapon-switch|angle|swap_angle,qm.weapon-switch|ease|swap_ease,qm.reload-flip|scope|flip_scope,qm.reload-flip|chance|flip_chance,qm.reload-flip|time|flip_time,qm.reload-flip|turn|flip_turn

local o = weave.options
local cfg = {
    swap_on = o.choice("swap_on", "开启换枪动画", 1, "开|关"),
    swap_scope = o.choice("swap_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    swap_duration = o.slider("swap_duration", "动画时长 (ms)", 300, 50, 2000),
    swap_slide = o.slider("swap_slide", "滑入距离", 40, 0, 100),
    swap_angle = o.slider("swap_angle", "旋转角度", 360, 0, 1440),
    swap_ease = o.choice("swap_ease", "缓动", 2, "线性|减速|平滑|回弹"),
    flip_on = o.choice("flip_on", "开启装填翻转", 1, "开|关"),
    flip_scope = o.choice("flip_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    flip_chance = o.slider("flip_chance", "触发概率 (%)", 100, 0, 100),
    flip_time = o.slider("flip_time", "时长 (ms)", 440, 80, 1200),
    flip_turn = o.choice("flip_turn", "旋转方向", 1, "顺握持方向|反向"),
}
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local swap, flip = {}, {}
local groups = {swap = swap, flip = flip}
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

local states = {}
weave.on("session.reset", function() table.clear(states) end)
weave.on("game.death", function(id) states[id] = nil end)
weave.on("options.changed", function(key)
    if string.match(key, "_on$") or string.match(key, "_scope$") then table.clear(states) end
end)
local function apply(id, a, i, _, selected, own)
    local slide = applies(swap, id, selected, own)
    local turn = applies(flip, id, selected, own)
    if not slide and not turn then return end
    local weapon, hit = a[i + 7], a[i + 8]
    local p = states[id]
    if not p or time - p.seen > 0.25 then
        states[id] = {w = weapon, hit = hit, seen = time}
        return
    end
    p.seen = time
    if p.w ~= weapon then
        p.w, p.hit, p.at, p.start = weapon, hit, time, nil
    elseif p.hit ~= hit then
        p.hit = hit
        if turn and weapon >= 2 and weapon <= 4 then
            p.start = if math.random(1, 100) <= flip.chance then time else nil
        end
    end
    local rotation, offset = 0, 0
    local left = math.cos(a[i + 5]) < 0
    if slide and p.at then
        local t = (time - p.at) * 1000 / swap.duration
        if t >= 1 then p.at = nil
        else
            local k = 1 - t
            if swap.ease == 2 then k = k^3
            elseif swap.ease == 3 then k = 1 - t*t*(3 - 2*t)
            elseif swap.ease == 4 then k = k*k*(2.7*k - 1.7) end
            local dir = if left then -1 else 1
            set(id, "weapon_x", -dir * swap.slide * k)
            offset = swap.slide * k * 0.45
            rotation = -dir * math.rad(swap.angle) * k
        end
    end
    if turn and p.start then
        local t = (time - p.start) * 1000 / flip.time
        if t >= 1 then p.start = nil
        else
            local dir = if left == (flip.turn == 1) then 1 else -1
            rotation += dir * t*t*(3 - 2*t) * math.pi * 2
            offset -= 9 * math.sin(math.pi * t)
        end
    end
    if (slide and p.at) or (turn and p.start) then
        set(id, "weapon_y", offset)
        set(id, "rotation", rotation)
    end
end
weave.on("render.players", function() each(apply) end)
