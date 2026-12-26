-- id=best.cursor
-- name=Best 准星残影
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=在世界中保留当前武器准星的多帧残影，按时间逐个淡出。
-- usage=移动游戏中的准星时出现。只使用客户端已加载的武器准星和表情，不读取任意本地图片。切换分身、聊天或停用后清空残影。
-- parameters=轨迹参照、每秒采样上限、保留份数、残影大小、持续时间 (毫秒)、图案、自选武器、表情编号、不透明度 (%)
-- tags=bc_cursor_trail
-- permissions=game.input
-- required=game.input

local o = weave.options
local cfg = {
    relative = o.choice("relative", "轨迹参照", 1, "跟随角色|留在地图"),
    rate = o.slider("rate", "每秒采样上限", 120, 24, 240),
    length = o.slider("length", "保留份数", 5, 1, 18),
    size = o.slider("size", "残影大小", 38, 8, 96),
    life = o.slider("life", "持续时间 (毫秒)", 200, 30, 500),
    style = o.choice("style", "图案", 1, "手持武器准星|自选武器准星|表情"),
    weapon = o.choice("weapon", "自选武器", 2, "锤子|手枪|霰弹枪|榴弹|激光|忍者"),
    emoji = o.slider("emoji", "表情编号", 1, 0, 15),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end

local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local capacity=19
-- 使用有界环形缓冲区。重载、切换分身、聊天和关掉跟随时丢弃上一个坐标系。
local xs,ys,ts,vs={}, {}, {}, {}
local owner,head,count,sample= -1,0,0,0
local function reset()
    owner,head,count,sample=-1,0,0,0
end
weave.on("control.lost",reset)
weave.on("session.reset",reset)
weave.on("options.changed",reset)
local function cursor()
    local a=weave.world.actor(weave.game.local_id())
    local p=weave.game.cursor_world()
    if not a[1] or not p[1] then reset() return end
    if owner~=a[1] then reset() owner=a[1] end
    local u,v=0,0
    if cfg.relative==1 then u,v=a[2],a[3] end
    local x,y=p[1]-u,p[2]-v
    if count>0 and ((xs[head]-x)^2+(ys[head]-y)^2>1024^2 or time-ts[head]>.5) then count=0 end
    if count==0 or time>=sample then
        if count==0 or (xs[head]-x)^2+(ys[head]-y)^2>0.25 then
            local speed=if count==0 then 0 else math.sqrt((xs[head]-x)^2+(ys[head]-y)^2)/math.max(0.001,time-ts[head])
            head=head%capacity+1
            xs[head],ys[head],ts[head],vs[head]=x,y,time,speed
            count=math.min(count+1,capacity)
            sample=time+1/cfg.rate
        end
    end
    return a,u,v,x,y
end
weave.on("world.after_names",function()
    local a,u,v,x,y=cursor()
    if not a then return end
    local kind=if cfg.style==3 then 1 else 2
    local id=if kind==1 then cfg.emoji elseif cfg.style==2 then cfg.weapon-1 else a[8]
    if id<0 or (kind==2 and id>5) then return end
    for j=math.min(count-1,cfg.length),1,-1 do
        local i=(head-1-j)%capacity+1
        local opacity=1-(time-ts[i])*1000/cfg.life
        if opacity>0 and (xs[i]-x)^2+(ys[i]-y)^2>3 then
            weave.draw.icon(kind,id,xs[i]+u,ys[i]+v,cfg.size,cfg.size,0,0xFFFFFF00+math.floor(cfg.alpha*2.55*opacity))
        end
    end
end)
