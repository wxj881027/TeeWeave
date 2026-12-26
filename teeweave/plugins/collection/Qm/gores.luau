-- id=qm.gores
-- name=Qm Gores 切锤
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=开火时切锤，松开后恢复手枪或原先的武器。手动切换优先。
-- usage=不改预测。普通 DDRace 服的 Gores 地图可自行将使用条件改为所有地图。
-- parameters=使用条件、携带其他武器
-- tags=qm_gores
-- permissions=game.input,game.weapon
-- required=game.input,game.weapon

local o = weave.options
local cfg = {
    where = o.choice("where", "使用条件", 1, "仅 Gores 模式|所有地图"),
    extra = o.choice("extra", "携带其他武器", 1, "暂停|恢复原先武器|仍切回手枪"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.weapon") then print("等待授权 game.weapon") return end

local active, original, held, slot, seen = false, nil, false, -1, nil
local function reset() original, held, seen = nil, false, nil end
weave.on("session.reset", function() reset() active = false end)
weave.on("control.lost", reset)
weave.on("tick", function(_, swap)
    local a = weave.world.actor(weave.game.local_id())
    active = a[1] ~= nil and a[8] ~= 5 and (cfg.where == 2 or string.find(string.lower(weave.game.mode()), "gores", 1, true) ~= nil)
    if swap or not active then reset() end
end)
weave.on("control.sample", function(s)
    if not active then return end
    if slot ~= s[1] then reset() slot = s[1] end
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] then reset() return end
    local bits = weave.world.weapons(a[1])
    if bits >= 0 and (bit32.band(bits, 3) ~= 3 or bit32.band(bits, 32) ~= 0) then reset() return end
    local extra = (bits >= 0 and bit32.band(bits, 28) ~= 0) or a[8] > 1
    if cfg.extra == 1 and extra then reset() return end
    if seen and s[10] ~= seen and s[10] ~= 0 then
        reset()
        held = s[7] ~= 0
        return
    end
    seen = s[10]
    if s[7] ~= 0 then
        if not held then original = if extra and cfg.extra == 2 then a[8] + 1 else 2 end
        held = true
        if original then weave.control.weapon(1) end
    else
        held = false
        if original then
            if a[8] + 1 == original then original = nil else weave.control.weapon(original) end
        end
    end
end)
