-- id=qm.team-glow
-- name=Qm 队伍光晕
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=根据 DDTeam 队伍编号为角色绘制不同颜色的渐隐光晕，可单独设置零队。
-- usage=加入 DDTeam 后按队号着色。对零队的显示可单独设置，按需调整光晕强度和半径。
-- parameters=应用范围、零队颜色、强度 (%)、光晕半径、配色
-- tags=qm_team_tee_glow

local o = weave.options
local cfg = {
    scope = o.choice("scope", "应用范围", 1, "全部|仅同队|仅自己"),
    zero = o.choice("zero", "零队颜色", 2, "关闭|自选|彩虹"),
    power = o.slider("power", "强度 (%)", 80, 0, 100),
    radius = o.slider("radius", "光晕半径", 29, 16, 72),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end

weave.on("world.before_players", function()
    local me = weave.game.local_id()
    local self = weave.world.actor(me)
    local a = weave.world.actors()
    for i = 1, #a, 18 do
        local team = a[i + 14]
        if cfg.scope == 3 and a[i] ~= me or cfg.scope == 2 and team ~= self[15] or team == 0 and cfg.zero == 1 then continue end
        local rgb = if team > 0 then hue(team / 64) elseif cfg.zero == 2 then colors[cfg.color] else hue(time * 0.2)
        for layer = 1, 5 do
            local r = 14 + (cfg.radius - 14) * layer / 5
            weave.draw.rect(a[i + 1] - r, a[i + 2] - r, 2 * r, 2 * r, rgb + math.floor((6 - layer) * cfg.power * 0.078), r)
        end
    end
end)
