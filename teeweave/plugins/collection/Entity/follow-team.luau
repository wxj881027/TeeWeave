-- id=entity.follow-team
-- name=Entity 跟随指定玩家入队
-- version=1.1.0
-- default=0
-- category=组队与社交
-- description=指定的在线玩家加入非公共队伍后，请求加入同一队。手动离队后等对方再次换队。
-- usage=填好目标的完整昵称后点「应用」。重名时跳过，锁队时可能需要邀请。
-- parameters=跟随角色、初次见到目标
-- tags=ec_auto_join_team
-- permissions=game.team
-- required=game.team
-- texts=target|目标的完整昵称

local o = weave.options
local cfg = {
    slot = o.choice("slot", "跟随角色", 1, "本体|分身|两者"),
    start = o.choice("start", "初次见到目标", 1, "立即跟随|等对方换队"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.team") then print("等待授权 game.team") return end

local defaults = {target = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 32 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local prev,who
weave.on("session.reset",function() prev,who = nil,nil end)
weave.on("tick",function()
    local c = weave.world.clock()
    if text.target == "" or not c[5] or c[7] == 1 then return end
    local map,target = teams(),nil
    for id in pairs(map) do
        if id ~= c[4] and id ~= c[5] and weave.game.name(id) == text.target then
            if target then return end
            target = id
        end
    end
    if not target then prev,who = nil,nil return end
    local team = map[target]
    local first = target ~= who
    if not first and team == prev then return end
    prev,who = team,target
    if first and cfg.start == 2 or team <= 0 or team >= weave.world.team_limit() then return end
    for conn = 0,1 do
        if (cfg.slot == 3 or cfg.slot == conn+1) and c[4+conn] >= 0 and map[c[4+conn]] ~= team then
            weave.team.join(conn,team)
        end
    end
end)
