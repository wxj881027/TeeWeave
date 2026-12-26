-- id=qm.keyword
-- name=Qm 关键词自动回复
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=收到指定的公开关键词后私聊回复。按完整消息、前缀或字面量包含匹配，不处理私信、服务器消息和自己的发言。
-- usage=在规则里填 你好=你好呀|在吗=我在 并点「应用」。默认空词表，清空可移除。
-- parameters=匹配方式、回复角色、冷却时间 (秒)、重复回复
-- tags=qm_auto_reply_cooldown
-- permissions=chat.direct
-- required=chat.direct
-- texts=rules|关键词和回复

local o = weave.options
local cfg = {
    match = o.choice("match", "匹配方式", 1, "整句|开头|包含"),
    who = o.choice("who", "回复角色", 1, "本体|分身优先|当前"),
    delay = o.slider("delay", "冷却时间 (秒)", 30, 5, 1800),
    repeatable = o.choice("repeatable", "重复回复", 1, "每人一次|按冷却"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.direct") then print("等待授权 chat.direct") return end

local defaults = {rules = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 512 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)

local sent,last = {},nil
weave.on("session.reset",function() table.clear(sent) last = nil end)
weave.on("chat.message",function(id,line)
    local c = weave.world.clock()
    if not c[6] or c[7] == 1 or id < 0 or id == c[4] or id == c[5] or text.rules == "" then return end
    if last and c[1] >= last and c[1]-last < cfg.delay*c[2] then return end
    local name = weave.game.name(id)
    if name == "" or cfg.repeatable == 1 and sent[id] == name then return end
    for pair in string.gmatch(text.rules,"[^|]+") do
        local key,value = string.match(pair,"^([^=]+)=(.+)$")
        if not key then continue end
        local pos = string.find(line,key,1,true)
        if pos and (cfg.match == 3 or cfg.match == 1 and #key == #line or cfg.match == 2 and pos == 1) then
            local conn = if cfg.who == 3 then c[6] elseif cfg.who == 2 and c[5] >= 0 then 1 else 0
            if weave.chat.whisper_from(conn,id,value) then sent[id],last = name,c[1] end
            return
        end
    end
end)
