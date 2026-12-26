-- id=qm.hit-emote
-- name=Qm 受击随机表情
-- version=1.1.0
-- default=0
-- category=组队与社交
-- description=检测到其他玩家锤击，或附近同时出现爆炸和受伤事件时，在游戏里发送随机表情。
-- usage=爆炸模式根据位置推断，服务器没有受伤事件时不会触发，无法区分自己的榴弹。
-- parameters=触发来源、表情间隔 (秒)
-- tags=qm_random_emote_on_hit
-- permissions=game.emote
-- required=game.emote

local o = weave.options
local cfg = {
    mode = o.choice("mode", "触发来源", 1, "锤击|爆炸|两者"),
    wait = o.slider("wait", "表情间隔 (秒)", 4, 2, 60),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.emote") then print("等待授权 game.emote") return end

-- 锤击事件不提供攻击者。只接受附近唯一一个近期挥锤的角色，歧义时跳过。
local function hitter(id, s, tick, events, actors)
    if s[1] ~= 1 then return nil end
    local near = false
    for i = 1,#events,4 do
        if events[i] == 1 and (events[i+1]-s[5])^2 + (events[i+2]-s[6])^2 <= 34^2 then
            near = true
            break
        end
    end
    if not near then return nil end
    local candidate
    for i = 1,#actors,18 do
        local other = actors[i]
        local age = tick - actors[i+8]
        if other ~= id and actors[i+7] == 0 and age >= 0 and age <= 4 then
            local p = weave.world.status(other)
            if p[1] == 1 and (p[5]-s[5])^2 + (p[6]-s[6])^2 <= 74^2 then
                if candidate then return nil end
                candidate = other
            end
        end
    end
    return candidate
end
local last
weave.on("session.reset",function() last = nil end)
weave.on("tick",function(tick)
    local c = weave.world.clock()
    if not c[6] or c[7] == 1 or last and tick >= last and tick-last < c[2]*cfg.wait then return end
    local e = weave.world.objects(4)
    if #e == 0 then return end
    local id = c[4+c[6]]
    local s = weave.world.status(id)
    if s[1] ~= 1 then return end
    local by = cfg.mode ~= 2 and hitter(id,s,tick,e,weave.world.actors())
    local blast,hit = false,false
    if cfg.mode > 1 then
        for i = 1,#e,4 do
            local d = (e[i+1]-s[5])^2+(e[i+2]-s[6])^2
            if e[i] == 2 and d < 135^2 then blast = true end
            if e[i] == 6 and d < 30^2 then hit = true end
        end
    end
    if (by or blast and hit) and weave.game.emote(math.random(0,15)) then last = tick end
end)
