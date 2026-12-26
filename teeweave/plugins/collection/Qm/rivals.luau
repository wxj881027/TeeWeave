-- id=qm.rivals
-- name=Qm 对手过滤
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=按私有名单或已标为对手的玩家过滤公开聊天。可选将这些玩家换为本地默认皮肤。
-- usage=填入 名字一|名字二 并点「应用」，清空可移除。按精确昵称匹配，无法保证玩家身份。过滤公开聊天、读取对手、替换外观各需授权。默认皮肤还需授权读取已安装皮肤。
-- parameters=匹配范围、公开消息、外观
-- tags=qm_warlist_block_enemy_chat
-- permissions=chat.filter,game.contacts,render.style,assets.skin
-- texts=names|对手昵称
-- needs=chat|chat.filter,skin|render.style

local o = weave.options
local cfg = {
    source = o.choice("source", "匹配范围", 1, "自填名单|游戏对手|两者任一"),
    chat = o.choice("chat", "公开消息", 1, "过滤|原样"),
    skin = o.choice("skin", "外观", 1, "原样|默认皮肤"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local defaults = {names = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 512 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local function matches(id,c,foes)
    if id<0 or id==c[4] or id==c[5] then return false end
    if cfg.source~=1 and foes[id] then return true end
    if cfg.source==2 or text.names=="" then return false end
    local name=weave.game.name(id)
    if name=="" then return false end
    for entry in string.gmatch(text.names,"[^|]+") do if entry==name then return true end end
    return false
end
local function opponents()
    local flags={}
    if cfg.source~=1 and weave.allowed("game.contacts") then
        local a=weave.game.contacts()
        for i=1,#a,5 do flags[a[i]]=a[i+3]==1 end
    end
    return flags
end
if weave.allowed("chat.filter") then
    weave.on("chat.review",function(id)
        if cfg.chat==1 and matches(id,weave.world.clock(),opponents()) then weave.chat.hide() end
    end)
end
if weave.allowed("render.style") and weave.allowed("assets.skin") then
    weave.on("render.players",function()
        if cfg.skin==1 then return end
        local c,a,foes=weave.world.clock(),weave.world.actors(),opponents()
        for i=1,#a,18 do
            if matches(a[i],c,foes) then weave.render.local_skin(a[i],"default") end
        end
    end)
end
