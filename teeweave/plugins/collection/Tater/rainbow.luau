-- id=tater.rainbow
-- name=Tater 武器与钩变色
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 独立为钩、武器及角色着色，支持连续变色、明暗脉动、暗色和按节拍换色。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    hook = o.choice("hook", "钩链和钩头", 1, "开|关"),
    weapon = o.choice("weapon", "武器", 1, "开|关"),
    tee = o.choice("tee", "角色", 2, "开|关"),
    mode = o.choice("mode", "变色模式", 1, "彩虹|脉动|暗色|随机"),
    speed = o.slider("speed", "速度 (%)", 100, 0, 500),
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
    local t = time*cfg.speed/400+id*0.15
    if cfg.mode == 4 then t = (math.sin(math.floor(t*8)*472.1)*200.53)%1 end
    local rgb = hue(t)
    if cfg.mode == 2 or cfg.mode == 3 then
        local light = if cfg.mode == 2 then 0.72+0.28*math.sin(t*12.56) else 0.36
        rgb = math.floor(bit32.extract(rgb,24,8)*light)*16777216 + math.floor(bit32.extract(rgb,16,8)*light)*65536 + math.floor(bit32.extract(rgb,8,8)*light)*256
    end
    if cfg.weapon == 1 then set(id,"weapon",rgb+255) end
    if cfg.hook == 1 then set(id,"hook",rgb+255) end
    if cfg.tee == 1 then set(id,"body",rgb+255) set(id,"feet",rgb+255) end
end
weave.on("render.players", function() each(style) end)
