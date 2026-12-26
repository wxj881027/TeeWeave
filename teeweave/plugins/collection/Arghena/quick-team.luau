-- id=arghena.quick-team
-- name=Arghena 快速组队
-- version=1.1.0
-- default=0
-- category=组队与社交
-- description=按键加入当前队或第一个空队。可带分身，确认入队后再申请锁队。
-- usage=给「组队或取消等待」绑定空闲键。按一次组队，再按一次取消等待锁队。队内有第三人时不接管。需要服务器练习时由你手动发送 /practice。
-- parameters=指定队伍 (0 自动)、带上分身、到齐后锁队
-- tags=cl_quick_join_team
-- permissions=game.bind,game.team
-- required=game.bind,game.team
-- actions=arghena.team|组队或取消等待

local o = weave.options
local cfg = {
    id = o.slider("id", "指定队伍 (0 自动)", 0, 0, 63),
    duo = o.choice("duo", "带上分身", 1, "开|关"),
    lock = o.choice("lock", "到齐后锁队", 1, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.team") then print("等待授权 game.team") return end

local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end

local pending
local function cancel() pending=nil end
weave.on("session.reset",cancel)
weave.on("game.binding_lost",cancel)
weave.on("game.binding",function(key,down)
    if not down or key~="arghena.team" then return end
    if pending then cancel() return end
    local c=weave.world.clock()
    if not c[6] or c[7]==1 then return end
    local conn=c[6]
    local me,other=c[4+conn],c[5-conn]
    if me<0 then return end
    if cfg.duo==2 then other=-1 end
    local map=teams()
    local limit=weave.world.team_limit()
    local target=cfg.id==0 and (map[me] or 0) or cfg.id
    if target>=limit then return end
    local busy={}
    for id,team in pairs(map) do
        if id~=me and id~=other then busy[team]=true end
    end
    if target==0 then
        for t=1,limit-1 do if not busy[t] then target=t break end end
    end
    if target<1 or busy[target] then return end
    if map[me]~=target and not weave.team.join(conn,target) then return end
    if other>=0 and map[other]~=target and not weave.team.join(1-conn,target) then return end
    if cfg.lock==1 then
        pending={conn=conn,id=me,other=other,team=target,start=c[1]}
    end
end)
weave.on("tick",function(tick,switched)
    local s=pending
    if not s then return end
    local c=weave.world.clock()
    if not c[6] or switched or c[6]~=s.conn or c[4+s.conn]~=s.id or c[7]==1
        or s.other>=0 and c[5-s.conn]~=s.other or tick<s.start or tick>s.start+c[2]*6 then cancel() return end
    local map=teams()
    for id,team in pairs(map) do
        if team==s.team and id~=s.id and id~=s.other then cancel() return end
    end
    if tick<s.start+c[2]*1.25 or map[s.id]~=s.team or s.other>=0 and map[s.other]~=s.team then return end
    if cfg.lock==1 and weave.world.status(s.id)[9]==0 then weave.team.lock(s.conn) end
    cancel()
end)
