-- id=arghena.cursor-trail
-- name=Arghena 准星轨迹
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=在地图中沿准星路径画出渐细的彩带，按采样时间或累计长度截断。
-- usage=只绘制游戏内的轨迹。聊天、菜单、切换分身和长距离传送时清空。按时间保留最多 190 个点，按距离模式会在停止移动后淡出。
-- parameters=轨迹参照、每秒采样上限、保留方式、持续时间 (毫秒)、最长距离、起点宽度（0 为细线）、逐渐淡出、逐渐收窄、取色方式、配色、不透明度 (%)
-- tags=cl_crosshair_trail
-- permissions=game.input
-- required=game.input
-- groups=relative|采样方式,width|线条形状,scheme|轨迹颜色

local o = weave.options
local cfg = {
    relative = o.choice("relative", "轨迹参照", 1, "跟随角色|留在地图"),
    rate = o.slider("rate", "每秒采样上限", 120, 24, 240),
    mode = o.choice("mode", "保留方式", 1, "固定时间|固定距离"),
    life = o.slider("life", "持续时间 (毫秒)", 200, 40, 1200),
    distance = o.slider("distance", "最长距离", 200, 10, 2000),
    width = o.slider("width", "起点宽度（0 为细线）", 8, 0, 30),
    fade = o.choice("fade", "逐渐淡出", 1, "是|否"),
    taper = o.choice("taper", "逐渐收窄", 1, "是|否"),
    scheme = o.choice("scheme", "取色方式", 2, "单色|彩虹|速度|角色|随机"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end

local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local vertices={}
local function paint()
    if #vertices>0 then weave.draw.mesh(vertices) table.clear(vertices) end
end
local function surface(x1,y1,c1,x2,y2,c2,x3,y3,c3,x4,y4,c4)
    local n=#vertices
    if n==6144 then paint() n=0 end
    vertices[n+1],vertices[n+2],vertices[n+3]=x1,y1,c1
    vertices[n+4],vertices[n+5],vertices[n+6]=x2,y2,c2
    vertices[n+7],vertices[n+8],vertices[n+9]=x3,y3,c3
    vertices[n+10],vertices[n+11],vertices[n+12]=x4,y4,c4
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function blend(a,b,weight)
    weight=math.clamp(weight,0,1)
    local function channel(k)
        local v=math.floor(a/k)%256
        return math.floor(v+((math.floor(b/k)%256)-v)*weight+0.5)*k
    end
    return channel(16777216)+channel(65536)+channel(256)
end
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local capacity=190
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
    if not a or count<2 or (cfg.mode==1 and (time-ts[head])*1000>=cfg.life) then return end
    local rgb=colors[cfg.color]
    if cfg.scheme==4 then
        local c=weave.world.colors(a[1])[1]
        if c then rgb=c-c%256 end
    end
    local function tint(t,i)
        local c=rgb
        if cfg.scheme==2 then c=hue(time*.42-.42*t)
        elseif cfg.scheme==3 then c=blend(0x70E9FF00,0xFF488900,vs[i]/2200)
        elseif cfg.scheme==5 then c=hue(i*.618) end
        local progress=if cfg.fade==1 then 1-t else 1
        -- 鼠标停下后也要清除距离模式的旧线段。
        local falloff=math.clamp((.5-(time-ts[head]))*8,0,1)
        return c+math.floor(cfg.alpha*2.55*progress*falloff)
    end
    local width=math.max(.5,cfg.width*.5)
    local ax,ay=x+u,y+v
    local travelled,prev=0,0
    local lastX,lastY
    local ca=tint(0,head)
    for j=0,count-1 do
        local i=(head-j-1)%capacity+1
        local bx,by=xs[i]+u,ys[i]+v
        local dx,dy=bx-ax,by-ay
        local len=math.sqrt(dx*dx+dy*dy)
        if len<.01 then continue end
        travelled+=len
        local t=if cfg.mode==1 then (time-ts[i])*1000/cfg.life else travelled/cfg.distance
        if t>1 then
            local cut=(1-prev)/math.max(.0001,t-prev)
            bx,by=ax+dx*cut,ay+dy*cut
            t=1
        end
        local nx,ny=-dy/len,dx/len
        local w=if cfg.taper==1 then width*(1-t) else width
        local cb=tint(t,i)
        local lx,ly=lastX or nx*width,lastY or ny*width
        -- 急转时沿新线段的法线重新开始，防止反向交叉。
        if lx*nx+ly*ny<0 then lx,ly=-lx,-ly end
        local rx,ry=nx*w,ny*w
        surface(ax+lx,ay+ly,ca,bx+rx,by+ry,cb,bx-rx,by-ry,cb,ax-lx,ay-ly,ca)
        if t>=1 then break end
        ax,ay,lastX,lastY,prev,ca=bx,by,rx,ry,t,cb
    end
    paint()
end)
