-- id=qm.resume
-- name=Qm 锤醒响应
-- version=2.0.0
-- default=0
-- category=游戏工具
-- description=共用一次锤醒判断，按需收起聊天、切到被救的分身或退出旁观。三种响应独立授权。
-- usage=默认仅收起聊天。切换角色和退出旁观分别打开后生效。附近多人同时挥锤、自己出锤或换手时不判为外部锤醒。可将收起聊天改为任意解冻。正在输入法组词时保留聊天，草稿只留在当前会话。
-- parameters=解冻时收起聊天、触发条件、当前冻结时切到被锤醒的角色、切换冷却 (毫秒)、锤醒时退出旁观、联动范围
-- tags=qm_auto_close_chat_on_unfreeze qm_auto_switch_on_unfreeze qm_auto_unspec_on_unfreeze 锤醒后收起聊天 锤醒切人 锤醒退出观战 qm.auto-switch qm.auto-unspec
-- permissions=chat.dismiss,game.dummy,game.spectate
-- groups=dismiss|收起聊天,switch|切换角色,unspec|退出旁观
-- needs=dismiss|chat.dismiss,trigger|chat.dismiss,switch|game.dummy,delay|game.dummy,unspec|game.spectate,both|game.spectate
-- conflicts=qm.auto-switch,qm.auto-unspec
-- imports=qm.auto-switch|delay|delay,qm.auto-unspec|both|both

local o = weave.options
local cfg = {
    dismiss = o.choice("dismiss", "解冻时收起聊天", 1, "开|关"),
    trigger = o.choice("trigger", "触发条件", 1, "外部锤醒|任何解除冻结"),
    switch = o.choice("switch", "当前冻结时切到被锤醒的角色", 2, "开|关"),
    delay = o.slider("delay", "切换冷却 (毫秒)", 900, 200, 5000),
    unspec = o.choice("unspec", "锤醒时退出旁观", 2, "开|关"),
    both = o.choice("both", "联动范围", 1, "仅当前|联动两个角色"),
}
weave.on("options.changed", function(key, value)
    cfg[key] = value
end)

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

local function thawed(s)
    return s[1] == 1 and s[8] == 0 and s[10] == 0 and s[7] ~= 0 and s[7] ~= -2
end

local function leave(conn, status)
    if status and (status[2] == 1 or status[3] == 1) then weave.game.unspec(conn) end
end

local lastSwitch, handled
weave.on("session.reset", function()
    lastSwitch, handled = nil, nil
end)
weave.on("tick", function(tick, swapped)
    if swapped or handled == tick then return end
    local dismiss = cfg.dismiss == 1 and weave.allowed("chat.dismiss")
    local switch = cfg.switch == 1 and weave.allowed("game.dummy")
    local unspec = cfg.unspec == 1 and weave.allowed("game.spectate")
    if not dismiss and not switch and not unspec then return end

    local clock = weave.world.clock()
    if not clock[6] or clock[7] == 1 then return end
    local active, other = clock[4 + clock[6]], clock[5 - clock[6]]
    if active < 0 then return end
    local a = weave.world.status(active)
    local both = unspec and cfg.both == 2
    switch = switch and other >= 0 and a[1] == 1 and a[7] ~= -2 and a[7] ~= 0 and a[8] ~= -2 and a[8] ~= 0
    if lastSwitch and tick >= lastSwitch and tick - lastSwitch < cfg.delay * clock[2] / 1000 then switch = false end
    local b = if (switch or both) and other >= 0 then weave.world.status(other) else nil

    -- 只在冻结由有到无的这一帧查询锤击，同帧的多个响应共享命中和角色快照。
    local checkA = (unspec or (dismiss and cfg.trigger == 1)) and thawed(a) and (a[7] == -1 or a[7] > clock[1])
    local checkB = b and thawed(b) and (b[7] == -1 or b[7] > clock[1])
    local hitA, hitB = false, false
    if checkA or checkB then
        local events = weave.world.objects(4)
        if #events > 0 then
            local actors = weave.world.actors()
            if checkA then
                local by = hitter(active, a, clock[1], events, actors)
                hitA = by and by ~= active and by ~= other
            end
            if checkB then
                local by = hitter(other, b, clock[1], events, actors)
                hitB = by and by ~= active and by ~= other
            end
        end
    end
    if dismiss and (hitA or (cfg.trigger == 2 and thawed(a))) then
        handled = tick
        weave.chat.dismiss()
    end
    if unspec and (hitA or (both and hitB)) then
        handled = tick
        if both then
            leave(0, if clock[6] == 0 then a else b)
            leave(1, if clock[6] == 1 then a else b)
        else
            leave(clock[6], a)
        end
    end
    if switch and hitB and weave.control.swap() then lastSwitch, handled = tick, tick end
end)
