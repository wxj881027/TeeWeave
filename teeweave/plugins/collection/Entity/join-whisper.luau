-- id=entity.join-whisper
-- name=Entity 指定玩家进服私聊
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=在指定名字的玩家加入当前服务器时发送一条自定义私聊。
-- usage=分别填写目标的完整昵称和私聊正文并点「应用」。已有玩家不会收到进服消息。
-- parameters=最短间隔 (秒)
-- tags=ec_auto_notify_on_join
-- permissions=chat.direct
-- required=chat.direct
-- texts=target|目标的完整昵称,message|私聊正文

local o = weave.options
local cfg = {
    cooldown = o.slider("cooldown", "最短间隔 (秒)", 30, 5, 600),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.direct") then print("等待授权 chat.direct") return end

local defaults = {target = "", message = "Hi!"}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 150 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local present,last
weave.on("session.reset",function() present,last = nil,nil end)
weave.on("tick",function(tick)
    local c = weave.world.clock()
    if not c[5] or c[7] == 1 or text.target == "" then present = nil return end
    local found
    for id in pairs(teams()) do
        if id ~= c[4] and id ~= c[5] and weave.game.name(id) == text.target then
            if found then present = true return end
            found = id
        end
    end
    if found and present == false and (not last or tick - last >= cfg.cooldown*c[2]) then
        if weave.chat.direct(found,text.message) then last = tick end
    end
    present = found ~= nil
end)
