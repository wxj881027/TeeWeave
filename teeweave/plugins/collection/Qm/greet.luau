-- id=qm.greet
-- name=Qm 好友进服问候
-- version=1.0.0
-- default=0
-- permissions=game.contacts,chat.direct,chat.send

-- 只对进入同服的新好友发送问候，跳过初始名单和自己的分身。
-- 操作 tw_text qm.greet hello 欢迎 {name} 进服。只需授权所选发送方式。
local o = weave.options
local cfg = {
    where = o.choice("where", "发送方式", 1, "私聊|公开"),
    cd = o.slider("cd", "发送间隔（秒）", 5, 1, 60),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.contacts") then print("等待授权 game.contacts") return end

local defaults = {hello = "Hi, {name}!"}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 150 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local function friends()
    local out, a = {}, weave.game.contacts()
    for i = 1, #a, 5 do
        if a[i + 1] == 1 then out[a[i]] = true end
    end
    return out
end
local old, due, first = {}, 0, true
weave.on("session.reset", function() old, due, first = {}, 0, true end)
weave.on("tick", function(tick)
    local c = weave.world.clock()
    if not c[4] or c[4] < 0 or c[7] ~= 0 then return end
    local fresh = {}
    for id in pairs(friends()) do
        local name = weave.game.name(id)
        fresh[id] = name
        if first or old[id] == name or name == "" or id == c[4] or id == c[5] or tick < due then continue end
        local msg = string.gsub(text.hello, "{name}", function() return name end)
        local sent = if cfg.where == 1 then weave.allowed("chat.direct") and weave.chat.direct(id, msg)
            else weave.allowed("chat.send") and weave.chat.send(msg)
        if sent then due = tick + cfg.cd * c[2] end
    end
    old, first = fresh, false
end)
