-- id=qm.mentions
-- name=Qm 只看相关聊天
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=隐藏其他玩家没有提到自己的公开消息。可同时保留分身、好友或额外称呼。
-- usage=其他称呼可填 朋友的称呼|另一个名字 。仅过滤原版已允许显示的他人公聊，系统消息、队聊、私聊和自己的消息保持不变。保留好友发言才需要联系人权限。填好后点「应用」。
-- parameters=识别 @名字、匹配边界、分身称呼和发言、好友发言、大小写
-- tags=qm_chat_related_only
-- permissions=chat.filter,game.contacts
-- required=chat.filter
-- texts=aliases|其他称呼
-- needs=friends|game.contacts

local o = weave.options
local cfg = {
    at = o.choice("at", "识别 @名字", 1, "开|关"),
    boundary = o.choice("boundary", "匹配边界", 1, "完整称呼|包含即可"),
    both = o.choice("both", "分身称呼和发言", 1, "保留|忽略"),
    friends = o.choice("friends", "好友发言", 2, "保留|按名字过滤"),
    case = o.choice("case", "大小写", 1, "忽略英文大小写|区分"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.filter") then print("等待授权 chat.filter") return end

local defaults = {aliases = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 128 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local function mentions(line,name)
    if name=="" then return false end
    if cfg.case==1 then name=string.lower(name) end
    local start=1
    repeat
        local a,b=string.find(line,name,start,true)
        if not a then return false end
        if cfg.boundary==2 then return true end
        if cfg.at==1 and a>1 and string.sub(line,a-1,a-1)=="@" then a-=1 end
        local left=a==1 or string.sub(line,a-1,a-1)==" "
        local right=b==#line or string.find(" .!?,:",string.sub(line,b+1,b+1),1,true)~=nil
        if not right then
            local mark=string.sub(line,b+1,b+3)
            right=mark~="" and string.find("。！？ ，：、",mark,1,true)~=nil
        end
        if left and right then return true end
        start=b+1
    until start>#line
    return false
end
weave.on("chat.review",function(id,line)
    local c=weave.world.clock()
    if not c[6] or c[4+c[6]]<0 then return end
    if cfg.case==1 then line=string.lower(line) end
    for conn=0,1 do
        local player=c[4+conn]
        if player>=0 and (conn==c[6] or cfg.both==1) then
            local name=weave.game.name(player)
            if name=="" or id==player or mentions(line,name) then return end
        end
    end
    if cfg.friends==1 and weave.allowed("game.contacts") then
        local list=weave.game.contacts()
        for i=1,#list,5 do if list[i]==id and list[i+1]==1 then return end end
    end
    for alias in string.gmatch(text.aliases,"[^|]+") do
        if mentions(line,alias) then return end
    end
    weave.chat.hide()
end)
