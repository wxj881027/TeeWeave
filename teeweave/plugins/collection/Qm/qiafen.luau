-- id=qm.qiafen
-- name=Qm 恰分邀请
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=匹配公开聊天中的完整恰分邀请后，用选定的本体或分身私聊回复。可额外授权临时给名字加「恰」。
-- usage=填写邀请私聊并点「应用」。临时改名需另授权修改昵称，并打开「末尾加恰」。仅 0.6 支持局内改名，名字不能超过 15 字节。
-- parameters=回复角色、改名、冷却时间 (秒)
-- tags=qm_qiafen_enabled
-- permissions=chat.direct,profile.alias
-- required=chat.direct
-- texts=message|邀请私聊
-- needs=suffix|profile.alias

local o = weave.options
local cfg = {
    who = o.choice("who", "回复角色", 1, "本体|分身优先"),
    suffix = o.choice("suffix", "改名", 2, "末尾加恰|保持原名"),
    cooldown = o.slider("cooldown", "冷却时间 (秒)", 600, 60, 1800),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.direct") then print("等待授权 chat.direct") return end

local defaults = {message = "恰"}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 150 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)

local function invitation(s)
    local line = string.gsub(s,"^%s+","")
    line = string.gsub(line,"？","?")
    line = string.gsub(line,"！","!")
    line = string.gsub(line,"。",".")
    line = string.gsub(line,"　"," ")
    line = string.gsub(line,"^%s+","")
    line = string.gsub(line,"[!?%.%s]+$","")
    if line == "恰分" or line == "恰分吗" or line == "有人恰分吗" or line == "有人要恰分吗" or line == "谁要恰分" then return true end
    for _,what in ipairs({"恰","恰分"}) do
        local word = what.."的"
        for _,prefix in ipairs({"","要","想"}) do if line == prefix..word.."改名" then return true end end
        for _,mid in ipairs({"","名字","名字后面"}) do if line == word..mid.."加恰" then return true end end
    end
    return false
end
local elapsed = 1e6
weave.on("frame",function(dt) elapsed += math.max(0,dt) end)
weave.on("chat.message",function(id,s)
    local c = weave.world.clock()
    if not c[6] or c[7] == 1 or id < 0 or id == c[4] or id == c[5] or elapsed < cfg.cooldown or not invitation(s) then return end
    local conn = if cfg.who == 2 and c[5] >= 0 then 1 else 0
    if not weave.chat.whisper_from(conn,id,text.message) then return end
    elapsed = 0
    if cfg.suffix == 1 and weave.allowed("profile.alias") then
        local name = weave.game.name(c[4+conn])
        if name ~= "" and #name <= 12 and string.sub(name,-3) ~= "恰" then weave.profile.alias(conn,name.."恰") end
    end
end)
