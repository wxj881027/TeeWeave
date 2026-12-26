-- id=qm.spawn-weapon
-- name=Qm 出生选枪
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=首次出生或确认死亡重生时选择已有武器。切换角色、手动换枪或按住开火会终止这次请求。
-- usage=建议在进服前启用。缺少武器快照时只尝试锤和手枪。
-- parameters=出生武器
-- tags=qm_spawn_weapon
-- permissions=game.input,game.weapon
-- required=game.input,game.weapon

local o = weave.options
local cfg = {
    weapon = o.choice("weapon", "出生武器", 1, "锤|手枪|霰弹枪|榴弹|激光"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.weapon") then print("等待授权 game.weapon") return end

local states, slot = {}, nil
weave.on("session.reset", function() table.clear(states) slot = nil end)
weave.on("game.death", function(id)
    local c = weave.world.clock()
    if id == c[4] or id == c[5] then
        states[id] = {wait = #weave.world.actor(id) > 0, untilTick = c[1] + c[2]}
    end
end)
weave.on("tick", function(tick, swap)
    local c = weave.world.clock()
    if not c[6] or c[7] ~= 0 then return end
    for id in pairs(states) do
        if id ~= c[4] and id ~= c[5] then states[id] = nil end
    end
    local id = c[4 + c[6]]
    slot = c[6]
    if id < 0 then return end
    local a = weave.world.actor(id)
    local state = states[id]
    if swap then states[id] = {done = true} return end
    if not state then state = {} states[id] = state end
    if state.done then return end
    if state.wait then
        if not a[1] then state.wait = false elseif tick >= state.untilTick then state.done = true end
        return
    end
    if not a[1] then
        if state.untilSelect then state.done = true end
        return
    end
    local bits = weave.world.weapons(id)
    local w = cfg.weapon
    if a[8] == 5 or a[8] + 1 == w or (if bits < 0 then w > 2 else bit32.band(bits, 2 ^ (w - 1)) == 0) then
        state.done = true
    elseif not state.untilSelect then
        state.untilSelect, state.weapon = tick + math.floor(c[2] * 0.25), w
    elseif tick >= state.untilSelect or state.weapon ~= w then
        state.done = true
    end
end)
weave.on("control.sample", function(s)
    local state = states[weave.game.local_id()]
    if not state or state.done or not state.untilSelect or s[1] ~= slot then return end
    if s[7] == 1 or s[10] ~= 0 or cfg.weapon ~= state.weapon then state.done = true return end
    weave.control.weapon(state.weapon)
end)
