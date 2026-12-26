-- id=best.progress-vote
-- name=Best 按地图进度投票
-- version=1.1.0
-- default=0
-- category=游戏工具
-- description=分批从起点和终点计算两张距离图。正在跑图且达到设定进度时，才按选择参与换图投票。
-- usage=默认跳过未知发起人，0.6 经常没有发起人信息。进度用静态邻接和普通传送口估计，不考虑玩家配合和动态门。超过 80 万格、起终点缺失、路径未算完或明显偏离时不投票。
-- parameters=最低进度 (%)、投票、未知发起人、随机地图、冻结区、允许绕行 (%)、每帧处理格数
-- tags=bc_auto_vote_use_progress
-- permissions=game.vote,game.contacts
-- required=game.vote,game.contacts

local o = weave.options
local cfg = {
    minimum = o.slider("minimum", "最低进度 (%)", 50, 1, 100),
    answer = o.choice("answer", "投票", 1, "反对|赞成"),
    unknown = o.choice("unknown", "未知发起人", 2, "按设置投票|跳过"),
    random = o.choice("random", "随机地图", 1, "包含|排除"),
    ice = o.choice("ice", "冻结区", 1, "可穿越|视为障碍"),
    detour = o.slider("detour", "允许绕行 (%)", 20, 0, 100),
    budget = o.slider("budget", "每帧处理格数", 1024, 256, 4096),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.vote") then print("等待授权 game.vote") return end
if not weave.allowed("game.contacts") then print("等待授权 game.contacts") return end

local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local function friends()
    local out, a = {}, weave.game.contacts()
    for i = 1, #a, 5 do
        if a[i + 1] == 1 then out[a[i]] = true end
    end
    return out
end

-- 只推算静态地图的连通距离。未知的动态路径不参与投票。
local job
local function clear() job=nil end
weave.on("session.reset",clear)
weave.on("game.map_ready",clear)
local function init()
    local info=weave.map.info()
    if not info[1] then return end
    local w,h=info[1],info[2]
    local n=w*h
    if n<=0 or n>800000 then
        job={mode="skip",ice=cfg.ice}
        print("地图超出进度估算范围，暂停自动投票")
        return
    end
    job={w=w,h=h,n=n,mode="scan",ice=cfg.ice,next=0,
        terrain=buffer.create(n),start=buffer.create(2*n),finish=buffer.create(2*n),
        queue=buffer.create(4*n),entries={},exits={},portals={},links=0,
        read=0,write=0,expanded={},shortest=math.huge,goals={}}
end
local function enqueue(j,id,step)
    if step>=65535 then j.mode="skip" return end
    local dist=if j.mode=="reverse" then j.finish else j.start
    if buffer.readu16(dist,2*id)~=0 or buffer.readu8(j.terrain,id)==0 then return end
    buffer.writeu16(dist,2*id,step+1)
    buffer.writeu32(j.queue,j.write*4,id)
    j.write+=1
end
local function blocked(k)
    return k==1 or k==2 or k==3 or (cfg.ice==2 and (k==9 or k==12 or k==144))
end
local function scan(j)
    local pos=j.next
    local width=math.min(j.w-pos%j.w,cfg.budget)
    local rows=if width==j.w then math.min(j.h-math.floor(pos/j.w),math.floor(cfg.budget/width)) else 1
    local region=weave.map.region(pos%j.w,math.floor(pos/j.w),width,rows,0)
    if #region~=width*rows then j.mode="skip" return end
    for i,v in ipairs(region) do
        local id=pos+i-1
        local g,f,k,num=v%256,bit32.extract(v,8,8),bit32.extract(v,16,8),bit32.extract(v,24,8)
        if blocked(g) or f==2 or cfg.ice==2 and (f==9 or f==12 or f==144) or k==31 or k==63 then continue end
        local goal=g==34 or f==34
        buffer.writeu8(j.terrain,id,if goal then 2 else 1)
        if g==33 or f==33 then enqueue(j,id,0) end
        if goal then
            if #j.goals>=4096 then j.mode="skip" return end
            table.insert(j.goals,id)
        end
        if num>0 and (k==10 or k==26 or k==27) then
            if j.links>=4096 then j.mode="skip" return end
            local list=if k==27 then j.exits else j.entries
            if not list[num] then list[num]={} end
            table.insert(list[num],id)
            j.portals[id]=if k==27 then -num else num
            j.links+=1
        end
    end
    j.next+=#region
    if j.next==j.n then j.mode=if j.write>0 and #j.goals>0 then "forward" else "skip" end
end
local function expand(j)
    local reverse=j.mode=="reverse"
    local distances=if reverse then j.finish else j.start
    local targets=if reverse then j.entries else j.exits
    for _=1,cfg.budget do
        if j.mode=="skip" then return end
        if j.read==j.write then
            if reverse then j.mode="ready" j.queue=nil return end
            if j.shortest==math.huge or j.shortest<=0 then j.mode="skip" return end
            j.mode,j.read,j.write="reverse",0,0
            table.clear(j.expanded)
            for _,goal in ipairs(j.goals) do enqueue(j,goal,0) end
            return
        end
        local id=buffer.readu32(j.queue,j.read*4)
        j.read+=1
        local step=buffer.readu16(distances,id*2)
        if not reverse and buffer.readu8(j.terrain,id)==2 then j.shortest=math.min(j.shortest,step-1) end
        local portal=(j.portals[id] or 0)*(if reverse then -1 else 1)
        if portal>0 then
            if not j.expanded[portal] then
                j.expanded[portal]=true
                if targets[portal] then
                    for _,dest in ipairs(targets[portal]) do enqueue(j,dest,step) end
                end
            end
            if not reverse then continue end
        end
        local function visit(nextId)
            -- 反向遍历时，普通地面不接受来自传送入口的直接步行边。
            if reverse and (j.portals[nextId] or 0)>0 then return end
            enqueue(j,nextId,step)
        end
        if id%j.w>0 then visit(id-1) end
        if id%j.w<j.w-1 then visit(id+1) end
        if id>=j.w then visit(id-j.w) end
        if id<j.n-j.w then visit(id+j.w) end
    end
end
weave.on("frame",function()
    if not job or job.ice~=cfg.ice then
        if job then clear() return end
        init()
    end
    if not job then return end
    if job.mode=="scan" then scan(job)
    elseif job.mode=="forward" or job.mode=="reverse" then expand(job) end
end)
local function farEnough(a)
    local j=job
    if not a[1] or not j or j.mode~="ready" or j.ice~=cfg.ice then return false end
    local x,y=math.floor(a[2]/32),math.floor(a[3]/32)
    if x<0 or y<0 or x>=j.w or y>=j.h then return false end
    local at=(y*j.w+x)*2
    local started=buffer.readu16(j.start,at)-1
    local left=buffer.readu16(j.finish,at)-1
    if started<0 or left<0 or started+left>j.shortest*(1+cfg.detour/100) then return false end
    return started+left>0 and started*100>=cfg.minimum*(started+left)
end
weave.on("vote.start",function(description,caller)
    local title=string.lower(description)
    if string.match(title,"^kick ") or string.match(title,"^pause ") or string.match(title,"^spectate ") or
        string.find(title,"funvote",1,true) or string.find(title,"change map",1,true) or
        string.find(title,"☐",1,true) or string.find(title,"☒",1,true) then return end
    local random=string.find(title,"random",1,true)
    if random and cfg.random==2 then return end
    if not (random or string.find(title,"map:",1,true) or string.find(title,"★",1,true) or string.find(title,"✰",1,true)) then return end
    local c,race=weave.world.clock(),weave.game.race()
    if not c[6] or not race[1] or race[1]<0 or race[3]~=0 then return end
    if caller<0 then
        if cfg.unknown==2 then return end
    else
        if caller==c[4] or caller==c[5] or friends()[caller] then return end
        local groups=teams()
        local team=groups[c[4+c[6]]]
        if team and team>0 and team==groups[caller] then return end
    end
    if farEnough(weave.world.actor(weave.game.local_id())) then weave.vote.cast(if cfg.answer==1 then -1 else 1) end
end)
