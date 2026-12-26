-- id=qm.accept-invite
-- name=Qm 自动接受组队邀请
-- version=1.1.0
-- default=0
-- category=组队与社交
-- description=收到有效的服务器邀请时请求加入该队。默认只在公共队时接受。
-- usage=识别 DDNet 标准英文邀请，服务器仍有最终决定权。
-- parameters=当前队伍、冷却（秒）
-- tags=qm_auto_accept_team_invite
-- permissions=game.team
-- required=game.team

local o = weave.options
local cfg = {
    scope = o.choice("scope", "当前队伍", 1, "仅公共队|允许切换队伍"),
    cooldown = o.slider("cooldown", "冷却（秒）", 5, 1, 60),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.team") then print("等待授权 game.team") return end

local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local last
weave.on("session.reset", function() last = nil end)
weave.on("team.invited", function(group)
    local c = weave.world.clock()
    if not c[1] or c[7] ~= 0 then return end
    local team = teams()[c[4 + c[6]]]
    if not team or group == team or (cfg.scope == 1 and team ~= 0) then return end
    if last and c[1] >= last and c[1] - last < cfg.cooldown * c[2] then return end
    if weave.team.join(c[6], group) then last = c[1] end
end)
