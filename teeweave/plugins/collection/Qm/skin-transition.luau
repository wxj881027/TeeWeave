-- id=qm.skin-transition
-- name=Qm 换肤过渡
-- version=1.1.0
-- default=0
-- category=外观
-- description=观察服务器公布的皮肤名称和配色变化，为本地显示的角色加上淡入、弹性缩放或闪色过渡。
-- usage=按服务器可见变化触发。本机轮换的动画在 Qm 本体和分身皮肤轮换中配置。
-- parameters=角色范围、切换样式、时长 (毫秒)、速度曲线、强度 (%)
-- tags=qm_skin_change_transition
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    mode = o.choice("mode", "切换样式", 1, "弹出|淡入|闪白|故障闪动|弹性"),
    duration = o.slider("duration", "时长 (毫秒)", 500, 80, 2000),
    ease = o.choice("ease", "速度曲线", 1, "匀速|先快后慢|先慢后快|平滑"),
    strength = o.slider("strength", "强度 (%)", 100, 0, 250),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local set = weave.render.set
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local row = weave.world.actor(weave.game.local_id())
        if row[1] then fn(row[1],row,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if cfg.scope == 2 and not own or cfg.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local saved={}
weave.on("session.reset",function() table.clear(saved) end)
weave.on("tick",function()
    local seen={}
    for _,id in ipairs(weave.game.players()) do
        local colors=weave.world.colors(id)
        if not colors[1] then continue end
        local skin,name=weave.game.skin(id),weave.game.name(id)
        local old=saved[id]
        if not old or old.name~=name then
            saved[id]={name=name,skin=skin,body=colors[1],feet=colors[2],start=-100}
        elseif old.skin~=skin or old.body~=colors[1] or old.feet~=colors[2] then
            old.start,old.skin,old.body,old.feet=time,skin,colors[1],colors[2]
        end
        seen[id]=true
    end
    for id in pairs(saved) do if not seen[id] then saved[id]=nil end end
end)
local function animate(id)
    local s=saved[id]
    if not s or cfg.strength==0 then return end
    local t=(time-s.start)*1000/cfg.duration
    if t<0 or t>=1 then return end
    if cfg.ease==2 then t=1-(1-t)^2 elseif cfg.ease==3 then t=t*t elseif cfg.ease==4 then t=t*t*(3-2*t) end
    local k=cfg.strength/100*(1-t)
    if cfg.mode==1 then
        set(id,"size",64+math.sin(t*math.pi)*k*22)
    elseif cfg.mode==2 then
        set(id,"opacity",math.max(0.12,1-0.8*k))
    elseif cfg.mode==3 then
        local function light(c)
            local function channel(offset)
                local v=bit32.extract(c,offset,8)
                return math.floor(v+(255-v)*math.min(1,k))
            end
            return channel(24)*16777216+channel(16)*65536+channel(8)*256+255
        end
        set(id,"body",light(s.body))
        set(id,"feet",light(s.feet))
    elseif cfg.mode==4 then
        set(id,"scale_x",1+math.sin(t*55)*k*0.16)
        set(id,"opacity",math.max(0.15,1-k*0.44*math.abs(math.sin(t*28))))
    else
        local sx=1+math.sin(t*14)*k*0.18
        set(id,"scale_x",sx)
        set(id,"scale_y",1/sx)
    end
end
weave.on("render.players",function() each(animate) end)
