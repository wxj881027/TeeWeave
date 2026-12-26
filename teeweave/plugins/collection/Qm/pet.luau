-- id=qm.pet
-- name=Qm 跟随宠物
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=跟随角色的悬浮宠物，有弹性、惯性和可选的墙面碰撞。可随角色改变眼神和表情。
-- usage=默认跟随角色外观。授权读取已安装皮肤后，可选择指定本地皮肤并填写 0.6 皮肤名，例如 twinbop。加载前或未找到时沿用角色外观。填好后点「应用」。
-- parameters=大小 (%)、不透明度 (%)、外观、表情、位置、距离、跟随速度、地图碰撞
-- tags=qm_pet_show
-- permissions=assets.skin
-- texts=skin|宠物皮肤名
-- groups=size|宠物外观,position|移动和碰撞
-- needs=skin|assets.skin

local o = weave.options
local cfg = {
    size = o.slider("size", "大小 (%)", 60, 10, 500),
    opacity = o.slider("opacity", "不透明度 (%)", 90, 10, 100),
    skin = o.choice("skin", "外观", 1, "跟随角色|指定本地皮肤"),
    expression = o.choice("expression", "表情", 1, "跟随角色|开心|平静|愤怒"),
    position = o.choice("position", "位置", 1, "高处漂浮|身后|左侧|右侧|头顶"),
    distance = o.slider("distance", "距离", 52, 16, 240),
    pace = o.slider("pace", "跟随速度", 9, 1, 24),
    collide = o.choice("collide", "地图碰撞", 1, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local defaults = {skin = "twinbop"}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 23 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)

local x, y, vx, vy, direction, time, id, lookX, lookY, fade
local function reset()
    x, y, vx, vy, direction, time, id, lookX, lookY, fade = nil,nil,0,0,1,0,-1,1,0,0
end
reset()
weave.on("session.reset", reset)
weave.on("frame", function(dt)
    local me = weave.game.local_id()
    local p = weave.world.actor(me)
    dt = math.clamp(dt,0,0.08)
    if not p[1] then
        fade = math.max(0,fade-dt*2)
        if fade==0 or id~=me then reset() end
        return
    end
    if p[7] ~= 0 then direction = p[7] end
    time += dt
    local side = if cfg.position==2 then -direction elseif cfg.position==3 then -1 elseif cfg.position==4 then 1 else 0
    local tx = p[2] + side * cfg.distance
    local ty = p[3] - (if side == 0 then cfg.distance else 22) + math.sin(time * 3) * 5
    if cfg.position==1 then
        local offset=cfg.distance+12+cfg.size*0.32
        tx=p[2]+(if x and x>p[2] then offset else -offset)
        ty=p[3]-offset-36+math.sin(time*0.5)*8
    end
    if not x or me~=id or (x-tx)^2+(y-ty)^2>512^2 then
        id,x,y,vx,vy,fade=me,tx,ty,0,0,0
    end
    fade=math.min(1,fade+dt)
    local speed=math.sqrt(vx*vx+vy*vy)
    local weight=math.min(1,speed/32)
    local scale=1-math.exp(-14*dt)
    lookX+=((1-weight)*math.cos(p[6])+weight*vx/math.max(1,speed)-lookX)*scale
    lookY+=((1-weight)*math.sin(p[6])+weight*vy/math.max(1,speed)-lookY)*scale
    local steps = math.max(1, math.ceil(dt * 120))
    local delta = dt / steps
    for _ = 1, steps do
        local k = cfg.pace
        vx += ((tx - x) * k * k - 1.6 * k * vx) * delta
        vy += ((ty - y) * k * k - 1.6 * k * vy) * delta
        local nx, ny = x + vx * delta, y + vy * delta
        if cfg.collide == 1 and weave.map.solid(nx, y) then vx *= -0.2 else x = nx end
        if cfg.collide == 1 and weave.map.solid(x, ny) then vy *= -0.2 else y = ny end
    end
end)
weave.on("world.after_players", function()
    if not x or fade<=0 then return end
    local emote=if cfg.expression==1 then math.clamp(weave.world.expression(id),0,5)
        elseif cfg.expression==2 then 2 elseif cfg.expression==3 then 0 else 3
    local alpha=fade*cfg.opacity/100
    if cfg.skin==2 and weave.allowed("assets.skin") and weave.draw.local_tee(text.skin,x,y,cfg.size*0.64,lookX,lookY,emote,alpha) then return end
    weave.draw.tee(id,x,y,cfg.size*0.64,lookX,lookY,emote,alpha)
end)
