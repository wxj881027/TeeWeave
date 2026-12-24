-- id=qm.resume
-- name=Qm 锤醒后收起聊天
-- version=1.0.0
-- default=0
-- permissions=chat.dismiss

-- 被其他玩家从冻结中锤醒时收起游戏聊天。保留公聊和队聊的草稿，下次打开同一频道恢复。
-- 操作 默认仅识别附近唯一外部玩家的锤击。多人同时挥锤、切换分身或正在输入法组词时不收起。草稿只存当前会话，带预填内容的绑定优先。
local o = weave.options
local cfg = {
    trigger = o.choice("trigger", "触发条件", 1, "外部锤醒|任何解除冻结"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.dismiss") then print("等待授权 chat.dismiss") return end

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
local function awoke(id, s, c)
    if s[1] ~= 1 or s[8] ~= 0 or s[10] ~= 0 then return false end
    if s[7] ~= -1 and s[7] <= c[1] then return false end
    local by = hitter(id, s, c[1], weave.world.objects(4), weave.world.actors())
    return by and by ~= c[4] and by ~= c[5]
end
local handled
weave.on("session.reset",function() handled = nil end)
weave.on("tick",function(t,swapped)
    if swapped or handled==t then return end
    local c=weave.world.clock()
    if not c[6] or c[7]==1 then return end
    local id=c[4+c[6]]
    if id<0 then return end
    local s=weave.world.status(id)
    if s[1]~=1 or s[8]~=0 or s[10]~=0 or s[7]==0 or s[7]==-2 then return end
    if cfg.trigger==2 or awoke(id,s,c) then
        handled=t
        weave.chat.dismiss()
    end
end)
