-- id=qm.skins
-- name=Qm 本体和分身皮肤轮换
-- version=1.1.0
-- default=0
-- category=外观
-- description=本体和分身分别维护轮换顺序。可按玩家名字借用当前皮肤，或者额外授权使用本地皮肤库。
-- usage=分别填写本体和分身的列表，用 | 分隔。0 毫秒只选一次。玩家模式列表为空时使用其他在线玩家。本地模式填已安装的 0.6 皮肤名，例如 default|bluekitty，载入前或找不到时保留原皮肤。仅影响本机。填好后点「应用」。
-- parameters=应用对象、来源、本体间隔 (毫秒)、分身间隔 (毫秒)、最多候选数、起点、后续顺序、切换动画、动画长度 (毫秒)
-- tags=qm_skin_queue_enabled
-- permissions=render.style,assets.skin
-- required=render.style
-- texts=main|本体列表,dummy|分身列表
-- groups=scope|角色和来源,delay|轮换规则,pulse|切换动画

local o = weave.options
local cfg = {
    scope = o.choice("scope", "应用对象", 1, "本体|分身|两者"),
    source = o.choice("source", "来源", 1, "当前玩家|本地皮肤名"),
    delay = o.slider("delay", "本体间隔 (毫秒)", 5000, 0, 600000),
    second = o.slider("second", "分身间隔 (毫秒)", 5000, 0, 600000),
    count = o.slider("count", "最多候选数", 20, 1, 64),
    random = o.choice("random", "起点", 1, "随机|从第一项"),
    order = o.choice("order", "后续顺序", 1, "依次|随机"),
    pulse = o.choice("pulse", "切换动画", 1, "弹跳|淡入|无"),
    duration = o.slider("duration", "动画长度 (毫秒)", 360, 100, 1500),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local defaults = {main = "", dummy = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 512 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)

local queues,time = {},0
weave.on("session.reset",function() table.clear(queues) time=0 end)
weave.on("game.map_ready",function() table.clear(queues) end)
weave.on("frame",function(dt) time+=math.max(0,dt)*1000 end)

local function update(conn,id,list,delay)
    if not id or id<0 or (cfg.scope<3 and cfg.scope~=conn+1) then queues[conn]=nil return end
    local s=queues[conn]
    if s and s.id==id and s.list==list and s.mode==cfg.source and s.count==cfg.count and
        (delay==0 or time-s.changed<delay) and (cfg.source==2 or weave.game.name(s.src)==s.name) then return end
    local options = {}
    if cfg.source==1 then
        local players=weave.game.players()
        table.sort(players)
        local function add(other,filter)
            if other==id or #options>=cfg.count then return end
            local label=weave.game.name(other)
            if label~="" and (not filter or filter==label) then table.insert(options,{other,label}) end
        end
        if list=="" then
            for _,other in ipairs(players) do add(other) end
        else
            for filter in string.gmatch(list,"[^|]+") do
                for _,other in ipairs(players) do add(other,filter) end
            end
        end
    elseif weave.allowed("assets.skin") then
        for name in string.gmatch(list,"[^|]+") do
            if #name<24 then table.insert(options,{-1,name}) end
            if #options>=cfg.count then break end
        end
    end
    if #options==0 then queues[conn]=nil return end
    local index=1
    if s and s.list==list and s.id==id and s.mode==cfg.source then
        index = s.idx%#options+1
        if cfg.order==2 and #options>1 then
            index=(s.idx-1+math.random(1,#options-1))%#options+1
        end
    elseif cfg.random==1 then index=math.random(1,#options) end
    local chosen=options[index]
    queues[conn]={id=id,idx=index,mode=cfg.source,src=chosen[1],name=chosen[2],
        list=list,changed=time,count=cfg.count,different=not s or s.src~=chosen[1] or s.name~=chosen[2]}
end
weave.on("tick",function()
    local c=weave.world.clock()
    update(0,c[4],text.main,cfg.delay)
    update(1,c[5],text.dummy,cfg.second)
end)
weave.on("render.players",function()
    local c=weave.world.clock()
    for conn,s in pairs(queues) do
        if s.id~=c[4+conn] or s.mode~=cfg.source or cfg.scope~=3 and cfg.scope~=conn+1 then continue end
        if s.mode==1 then
            if weave.game.name(s.src)~=s.name or not weave.render.set(s.id,"skin",s.src) then continue end
        else
            if not weave.allowed("assets.skin") or not weave.render.local_skin(s.id,s.name) then continue end
        end
        local t=(time-s.changed)/cfg.duration
        if s.different and t<1 then
            if cfg.pulse==1 then
                weave.render.set(s.id,"size",64+18*math.sin(t*5.6)*(1-t))
            elseif cfg.pulse==2 then
                weave.render.set(s.id,"opacity",0.36+0.64*math.sqrt(t))
            end
        end
    end
end)
