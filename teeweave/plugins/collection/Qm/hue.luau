-- id=qm.hue
-- name=Qm 角色色相循环
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 让本体、分身或其他角色在本地画面循环变色，可分开设置身体与脚的相位。
-- 操作 仅本地着色，不提交服务器外观变更。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    speed = o.slider("speed", "色相每秒度数", 72, 0, 360),
    offset = o.slider("offset", "脚部相位", 32, 0, 360),
    part = o.choice("part", "作用部位", 1, "全身|身体|脚"),
    phase = o.choice("phase", "不同角色", 1, "同步|错开"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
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
local function style(id)
    local t = time*cfg.speed/360 + (if cfg.phase == 2 then id*0.38197 else 0)
    if cfg.part ~= 3 then set(id,"body",hue(t)+255) end
    if cfg.part ~= 2 then set(id,"feet",hue(t+cfg.offset/360)+255) end
end
weave.on("render.players", function() each(style) end)
