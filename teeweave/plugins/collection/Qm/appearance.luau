-- id=qm.appearance
-- name=Qm 皮肤描边、变色和形变
-- version=2.0.0
-- default=0
-- category=外观
-- description=给皮肤原轮廓描边，为身体与脚部循环着色，角色加速或撞击时产生果冻形变。
-- usage=默认只描边。描边宽度单位为 0.1 世界像素，颜色与形变仅本机可见。形变会与 Arghena「转向、眼神和弹簧动画」中的弹簧效果竞争同一缩放值，建议两者只开一个。
-- parameters=开启皮肤描边、生效范围、线宽 (十分之一像素)、边线颜色、不透明度 (%)、开启色相循环、角色范围、色相每秒度数、脚部相位、作用部位、不同角色、开启果冻形变、变形强度 (%)、弹性持续 (ms)、回弹次数
-- tags=qm_skin_outline_local qm_cycle_tee_hue qm_jelly_tee 皮肤描边 角色色相循环 果冻角色 qm.skin-outline qm.hue qm.jelly
-- permissions=render.style
-- required=render.style
-- groups=edge_on|皮肤描边,tint_on|色相循环,jelly_on|果冻形变
-- conflicts=qm.skin-outline,qm.hue,qm.jelly
-- imports=qm.skin-outline|scope|edge_scope,qm.skin-outline|width|edge_width,qm.skin-outline|color|edge_color,qm.skin-outline|alpha|edge_alpha,qm.hue|scope|tint_scope,qm.hue|speed|tint_speed,qm.hue|offset|tint_offset,qm.hue|part|tint_part,qm.hue|phase|tint_phase,qm.jelly|scope|jelly_scope,qm.jelly|strength|jelly_strength,qm.jelly|duration|jelly_duration,qm.jelly|wiggle|jelly_wiggle

local o = weave.options
local cfg = {
    edge_on = o.choice("edge_on", "开启皮肤描边", 1, "开|关"),
    edge_scope = o.choice("edge_scope", "生效范围", 2, "自己|本体和分身|所有人|其他玩家"),
    edge_width = o.slider("edge_width", "线宽 (十分之一像素)", 25, 2, 120),
    edge_color = o.choice("edge_color", "边线颜色", 6, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白|墨黑"),
    edge_alpha = o.slider("edge_alpha", "不透明度 (%)", 80, 4, 100),
    tint_on = o.choice("tint_on", "开启色相循环", 2, "开|关"),
    tint_scope = o.choice("tint_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    tint_speed = o.slider("tint_speed", "色相每秒度数", 72, 0, 360),
    tint_offset = o.slider("tint_offset", "脚部相位", 32, 0, 360),
    tint_part = o.choice("tint_part", "作用部位", 1, "全身|身体|脚"),
    tint_phase = o.choice("tint_phase", "不同角色", 1, "同步|错开"),
    jelly_on = o.choice("jelly_on", "开启果冻形变", 2, "开|关"),
    jelly_scope = o.choice("jelly_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    jelly_strength = o.slider("jelly_strength", "变形强度 (%)", 50, 0, 100),
    jelly_duration = o.slider("jelly_duration", "弹性持续 (ms)", 300, 60, 1200),
    jelly_wiggle = o.slider("jelly_wiggle", "回弹次数", 2, 1, 4),
}
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local edge, tint, jelly = {}, {}, {}
local groups = {edge = edge, tint = tint, jelly = jelly}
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

local function outline(id)
    local c=(colors[edge.color] or 0x10122300)+math.floor(edge.alpha*2.55)
    weave.render.outline(id,c,c,0,edge.width/10)
end
local function paint(id)
    local t = time*tint.speed/360 + (if tint.phase == 2 then id*0.38197 else 0)
    if tint.part ~= 3 then set(id,"body",hue(t)+255) end
    if tint.part ~= 2 then set(id,"feet",hue(t+tint.offset/360)+255) end
end
local states = {}
weave.on("session.reset", function() table.clear(states) end)
weave.on("game.death", function(id) states[id] = nil end)
local function bounce(id,a,i)
    local p = states[id]
    local vx,vy = a[i+3],a[i+4]
    if not p or time-p.seen > 0.25 then p = {vx=vx,vy=vy} states[id] = p end
    local impact = if math.abs(p.vy-vy) > 4 then (if p.vy > 2 then 1 else -1)*math.abs(p.vy-vy) else -math.abs(vx-p.vx)
    if math.abs(impact) > 4 then p.start,p.power = time,math.clamp(impact/36,-0.5,0.5) end
    p.vx,p.vy,p.seen = vx,vy,time
    if not p.start then return end
    local t = (time-p.start)*1000/jelly.duration
    if t >= 1 then p.start = nil return end
    local f = p.power*math.cos(t*math.pi*jelly.wiggle)*(1-t)^2*jelly.strength/100
    if math.abs(f) > 0.001 then set(id,"scale_x",1+f) set(id,"scale_y",1/(1+f)) end
end

weave.on("options.changed", function(key)
    if key == "jelly_on" or key == "jelly_scope" then table.clear(states) end
end)
local function apply(id, a, i, _, selected, own)
    if applies(edge, id, selected, own) then outline(id) end
    if applies(tint, id, selected, own) then paint(id) end
    if applies(jelly, id, selected, own) then bounce(id, a, i) end
end
weave.on("render.players", function() each(apply) end)
