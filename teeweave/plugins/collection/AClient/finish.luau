-- id=aclient.finish
-- name=AClient 材质着色
-- version=1.1.0
-- default=0
-- category=外观
-- description=基于角色原色计算粉彩、亮漆、金属、霓虹和哑光效果。亮漆和金属可随运动产生扫光。
-- usage=无自定义颜色时使用指定配色。与同时要求身体变色的插件冲突时回到原色。
-- parameters=角色范围、材质、强度 (%)、动态反光、反光速度 (%)、同步脚部、配色
-- tags=ac_tee_finish_mode
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    mode = o.choice("mode", "材质", 3, "粉彩|亮漆|金属|霓虹|哑光"),
    strength = o.slider("strength", "强度 (%)", 75, 10, 100),
    shine = o.choice("shine", "动态反光", 1, "开|关"),
    speed = o.slider("speed", "反光速度 (%)", 100, 0, 300),
    feet = o.choice("feet", "同步脚部", 1, "开|关"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function blend(a,b,weight)
    weight=math.clamp(weight,0,1)
    local function channel(k)
        local v=math.floor(a/k)%256
        return math.floor(v+((math.floor(b/k)%256)-v)*weight+0.5)*k
    end
    return channel(16777216)+channel(65536)+channel(256)
end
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

local function finish(id,a,i)
    local base=weave.world.colors(id)
    if not base[1] then return end
    local c=base[3]==1 and base[1] or colors[cfg.color]
    local lo,hi,angle=c,c,1.57
    if cfg.mode==1 then
        lo,hi=blend(c,0xFFFFFF00,0.8),blend(c,0xFFDFEE00,0.45)
    elseif cfg.mode==2 or cfg.mode==3 then
        local pulse=cfg.shine==1 and math.sin(time*cfg.speed/55+a[i+1]*0.008) or 0
        local metal=cfg.mode==3
        lo=blend(c,0xFCFFFF00,(metal and 0.85 or 0.65)+pulse*0.15)
        hi=blend(c,0x161E4300,(metal and 0.78 or 0.28)-pulse*0.1)
        angle+=pulse*1.72
    elseif cfg.mode==4 then
        lo,hi=blend(c,0xFCFFFF00,0.62),blend(c,colors[cfg.color],0.9)
    else
        lo,hi=blend(c,0x68778300,0.29),blend(c,0x4D576000,0.48)
    end
    local w=cfg.strength/100
    weave.render.gradient(id,blend(base[1],lo,w)+255,blend(base[1],hi,w)+255,angle)
    if cfg.feet==1 then weave.render.set(id,"feet",blend(base[2],hi,w*0.77)+255) end
end
weave.on("render.players",function() each(finish) end)
