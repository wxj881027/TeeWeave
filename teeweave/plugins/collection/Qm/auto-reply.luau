-- id=qm.auto-reply
-- name=Qm 暂离与屏蔽回复
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=公开聊天提及自己时，私聊回复屏蔽的玩家或在切到后台时说明暂离。
-- usage=在「暂离回复」填「我正在忙」，或在「屏蔽回复」填「我看不到你的消息」，点对应行的「应用」。清空后再点「应用」可恢复默认。
-- parameters=回复条件、全局冷却（秒）、同一玩家
-- tags=qm_auto_reply_muted
-- permissions=chat.respond
-- required=chat.respond
-- texts=away|暂离回复,muted|屏蔽回复

local o = weave.options
local cfg = {
    mode = o.choice("mode", "回复条件", 1, "后台或屏蔽|仅后台|仅屏蔽"),
    cooldown = o.slider("cooldown", "全局冷却（秒）", 3, 1, 60),
    once = o.choice("once", "同一玩家", 1, "每种原因只回一次|冷却后可重发"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.respond") then print("等待授权 chat.respond") return end

local defaults = {away = "I'm currently away.", muted = "I can't see your messages."}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 150 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local seen, last = {}, nil
weave.on("session.reset", function() table.clear(seen) last = nil end)
weave.on("chat.mention", function(id, muted, away)
    local why = if muted and cfg.mode ~= 2 then "muted" elseif away and cfg.mode ~= 3 then "away" else nil
    if not why then return end
    local c = weave.world.clock()
    if not c[1] or (last and c[1] >= last and c[1] - last < c[2] * cfg.cooldown) then return end
    local token = why .. "\n" .. weave.game.name(id)
    if cfg.once == 1 and seen[id] == token then return end
    if weave.chat.reply(text[why]) then seen[id], last = token, c[1] end
end)
