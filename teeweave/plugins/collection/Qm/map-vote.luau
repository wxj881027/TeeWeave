-- id=qm.map-vote
-- name=Qm 地图投票
-- version=1.1.0
-- default=0
-- category=游戏工具
-- description=跑图达到指定时间后参与换图投票，跳过已知的自己、好友和队友。
-- usage=按投票标题分类，0.6 通常无法识别发起人。自定义服务器可能使用其他标题。要发送附言请另授权公开聊天并填写正文，清空可移除。填好后点「应用」。
-- parameters=最少跑图时间（分钟）、选择、未知发起人、随机地图
-- tags=qm_auto_vote_when_far
-- permissions=game.vote,game.contacts,chat.send
-- required=game.vote,game.contacts
-- texts=message|投票附言

local o = weave.options
local cfg = {
    minutes = o.slider("minutes", "最少跑图时间（分钟）", 5, 0, 180),
    vote = o.choice("vote", "选择", 1, "反对|赞成"),
    unknown = o.choice("unknown", "未知发起人", 1, "仍按设置投票|跳过"),
    random = o.choice("random", "随机地图", 1, "包含|跳过"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.vote") then print("等待授权 game.vote") return end
if not weave.allowed("game.contacts") then print("等待授权 game.contacts") return end

local defaults = {message = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 150 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
if weave.allowed("chat.send") then
    weave.on("vote.submitted",function()
        local value=text.message
        if value~="" then weave.chat.send(value) end
    end)
end
local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local function friends()
    local out, a = {}, weave.game.contacts()
    for i = 1, #a, 5 do
        if a[i + 1] == 1 then out[a[i]] = true end
    end
    return out
end
local function contains(s, token) return string.find(s, token, 1, true) ~= nil end
weave.on("vote.start", function(description, caller)
    local s = string.lower(description)
    if string.match(s, "^kick ") or string.match(s, "^pause ") or string.match(s, "^spectate ") or
        contains(s, "funvote") or contains(s, "change map") or contains(s, "☐") or contains(s, "☒") then return end
    local random = contains(s, "random")
    if random and cfg.random == 2 then return end
    if not (random or contains(s, "map:") or contains(s, "★") or contains(s, "✰")) then return end
    local race = weave.game.race()
    if not race[2] or race[2] < cfg.minutes * 60 then return end
    local c, ids = weave.world.clock(), teams()
    if caller < 0 then
        if cfg.unknown == 2 then return end
    else
        if caller == c[4] or caller == c[5] or friends()[caller] then return end
        local team = ids[c[4 + c[6]]]
        if team and team > 0 and team == ids[caller] then return end
    end
    weave.vote.cast(if cfg.vote == 1 then -1 else 1)
end)
