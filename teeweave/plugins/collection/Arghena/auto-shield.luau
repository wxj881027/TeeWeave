-- id=arghena.auto-shield
-- name=Arghena 本地防刷屏
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=根据短时间的连续发言、提及、入队后发言和频繁改名累计分数。达到阈值时限时隐藏公开聊天，可选隐藏表情。
-- usage=好友豁免需要 game.contacts，隐藏表情需要 render.style。默认不隔离刚进服的玩家。仅在内存维护，切图或禁用即清除。
-- parameters=聊天分数阈值、表情分数阈值、临时屏蔽 (秒)、新玩家观察期 (秒)、安静多久减分 (秒)、好友豁免
-- tags=tc_arghena_auto_shield
-- permissions=chat.filter,game.contacts,render.style
-- required=chat.filter
-- needs=friends|game.contacts,emote|render.style

local o = weave.options
local cfg = {
    threshold = o.slider("threshold", "聊天分数阈值", 6, 1, 20),
    emote = o.slider("emote", "表情分数阈值", 9, 1, 20),
    mute = o.slider("mute", "临时屏蔽 (秒)", 1200, 30, 7200),
    eval = o.slider("eval", "新玩家观察期 (秒)", 0, 0, 60),
    decay = o.slider("decay", "安静多久减分 (秒)", 30, 5, 180),
    friends = o.choice("friends", "好友豁免", 1, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.filter") then print("等待授权 chat.filter") return end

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

local records,immune = {},{}
local first,scan
weave.on("session.reset",function() table.clear(records) first,scan = nil,nil end)
local function add(r,value,t)
    r.score = math.min(99,r.score+value)
    r.decay = t+cfg.decay
    if t < r.observe then r.observe = t+cfg.eval end
    if r.score >= cfg.threshold then r.mute = t+cfg.mute end
    if r.score >= cfg.emote then r.emote = t+cfg.mute end
end
local function track(id,t,name,group)
    local r = records[id]
    if not r or t < r.birth then
        r = {name=name,group=group,score=0,birth=t,times={},mute=0,emote=0,decay=t+cfg.decay,
            observe=t+(if first then cfg.eval else 0),mentions=0,changes=0}
        records[id] = r
    end
    if t >= r.decay then
        r.score = math.max(0,r.score-1)
        r.decay = t+cfg.decay
    end
    if group and group ~= r.group then
        r.group = group
        if group > 0 then r.joined = t end
    end
    if r.name ~= name then
        r.name = name
        if not r.start or t-r.start > 20 then r.start,r.changes = t,0 end
        r.changes += 1
        if r.changes == 3 then add(r,3,t) end
    end
    return r
end
local function own(id,c)
    return id == c[4] or id == c[5] or cfg.friends == 1 and immune[id]
end
weave.on("tick",function(tick)
    local c = weave.world.clock()
    if not c[2] then return end
    local t = tick/c[2]
    if scan and t >= scan and t-scan < 0.25 then return end
    scan = t
    local map = teams()
    if weave.allowed("game.contacts") and cfg.friends == 1 then immune = friends() end
    for id in pairs(records) do if not map[id] or own(id,c) then records[id] = nil end end
    for id,group in pairs(map) do
        if not own(id,c) then track(id,t,weave.game.name(id),group) end
    end
    first = true
end)
weave.on("chat.review",function(id,msg)
    local c = weave.world.clock()
    if not c[2] or own(id,c) then return end
    local t = c[1]/c[2]
    local r = track(id,t,weave.game.name(id))
    local times = r.times
    while times[1] and t-times[1] > 20 do table.remove(times,1) end
    if #times == 0 then r.fast,r.burst,r.mentions = false,false,0 end
    if #times >= 20 then table.remove(times,1) end
    table.insert(times,t)
    if #times >= 3 and t-times[#times-2] <= 10 and not r.fast then r.fast = true add(r,3,t) end
    if #times >= 5 and not r.burst then r.burst = true add(r,4,t) end
    if string.find(msg,"@",1,true) and r.mentions < math.max(3,cfg.threshold) then
        r.mentions += 1
        add(r,1,t)
    end
    if r.joined and not r.talk and t-r.joined <= 10 and t-r.birth <= 30 then r.talk = true add(r,2,t) end
    if t < r.observe or t < r.mute then weave.chat.hide() end
end)
if weave.allowed("render.style") then
    weave.on("render.players",function()
        local c = weave.world.clock()
        if c[2] then
            for id,r in pairs(records) do
                if r.emote > c[1]/c[2] and not own(id,c) then weave.render.set(id,"emoticon",0) end
            end
        end
    end)
end
