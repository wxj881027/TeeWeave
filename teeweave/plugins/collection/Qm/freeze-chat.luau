-- id=qm.freeze-chat
-- name=Qm 冻结通知动作
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=进入冻结时按概率发送自定义公开消息或游戏表情。每次连续冻结最多一次。
-- usage=默认只尝试表情。公开消息需要授权发送聊天，选择公开消息或两者模式并填写正文。填好后点「应用」。
-- parameters=触发概率 (%)、执行动作、表情编号、冷却时间 (秒)
-- tags=qm_freeze_chat_enabled
-- permissions=game.emote,chat.send
-- texts=message|冻结时的公开消息
-- needs=icon|game.emote

local o = weave.options
local cfg = {
    chance = o.slider("chance", "触发概率 (%)", 100, 1, 100),
    mode = o.choice("mode", "执行动作", 1, "表情|公开消息|两者"),
    icon = o.slider("icon", "表情编号", 2, 0, 15),
    interval = o.slider("interval", "冷却时间 (秒)", 20, 3, 600),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local defaults = {message = ""}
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

local cold,last = {},nil
weave.on("session.reset",function() table.clear(cold) last = nil end)
weave.on("tick",function(tick,swapped)
    local c = weave.world.clock()
    if not c[6] or c[7] == 1 then return end
    local id = c[4+c[6]]
    local a = weave.world.actor(id)
    if not a[1] then cold[id] = nil return end
    local active = frozen(a,1,tick)
    local before = cold[id]
    cold[id] = active
    if swapped or before ~= false or not active or last and tick >= last and tick-last < cfg.interval*c[2] then return end
    if math.random(1,100) > cfg.chance then return end
    if cfg.mode ~= 2 and weave.allowed("game.emote") then weave.game.emote(cfg.icon) end
    if cfg.mode ~= 1 and weave.allowed("chat.send") and text.message ~= "" then weave.chat.send(text.message) end
    last = tick
end)
