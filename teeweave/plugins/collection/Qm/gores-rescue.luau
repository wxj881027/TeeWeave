-- id=qm.gores-rescue
-- name=Qm Gores 落水求救
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=受控角色连续冻结后，向最近的未冻队友私聊一次。每次落水只选择一次接收人。
-- usage=填写私聊正文并点「应用」，例如「请帮一下」。只联系当前可见、队伍一致的真实玩家。
-- parameters=冻结后等待（秒）、求救冷却（秒）、使用条件
-- tags=qm_gores_rescue_enabled
-- permissions=chat.direct
-- required=chat.direct
-- texts=message|求救私聊

local o = weave.options
local cfg = {
    delay = o.slider("delay", "冻结后等待（秒）", 3, 1, 15),
    cooldown = o.slider("cooldown", "求救冷却（秒）", 30, 5, 120),
    mode = o.choice("mode", "使用条件", 1, "仅 Gores 模式|所有地图"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.direct") then print("等待授权 chat.direct") return end

local defaults = {message = "bbb"}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 150 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local falls, last = {}, nil
weave.on("session.reset", function() table.clear(falls) last = nil end)
weave.on("tick", function(t)
    local c = weave.world.clock()
    if not c[6] or c[7] ~= 0 or (cfg.mode == 1 and not string.find(string.lower(weave.game.mode()), "gores", 1, true)) then return end
    for conn = 0, 1 do
        local id = c[4 + conn]
        local me = weave.world.actor(id)
        if not me[1] or not frozen(me, 1, t) then falls[conn] = nil continue end
        local fall = falls[conn]
        if not fall or fall.id ~= id or t < fall.start then fall = {start=t, id=id} falls[conn] = fall end
        if conn ~= c[6] then fall.done = true end
        if fall.done or t - fall.start < cfg.delay * c[2] then continue end
        fall.done = true
        if last and t - last < cfg.cooldown * c[2] then continue end
        local a, who, dist = weave.world.actors(), nil, math.huge
        for i = 1, #a, 18 do
            if a[i] == c[4] or a[i] == c[5] or a[i+14] ~= me[15] or frozen(a,i,t) then continue end
            local d = (me[2]-a[i+1])^2 + (me[3]-a[i+2])^2
            if d < dist then who, dist = a[i], d end
        end
        if who and weave.chat.direct(who, text.message) then last = t end
    end
end)
