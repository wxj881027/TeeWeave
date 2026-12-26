-- id=arghena.duo-path
-- name=Arghena 双人枪线与榴弹落点
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=同时预览本体和分身的激光反弹、霰弹枪拉力方向及榴弹弹道，独立追踪已射出的榴弹。
-- usage=只读当前游戏可见的角色、弹丸和活动调参。其他区域、移动目标和传送后的路径不在此预览内。选择按住钩线时才需要输入权限。
-- parameters=预览角色、激光和榴弹预瞄、激光反弹、霰弹枪拉力、榴弹预瞄、已射出榴弹、线宽、反弹次数上限、配色、分身配色
-- tags=cl_dummy_grenade_prediction
-- permissions=game.input
-- groups=scope|角色和触发条件,beam|轨迹预览,width|线条和配色

local o = weave.options
local cfg = {
    scope = o.choice("scope", "预览角色", 2, "本体|两者|分身"),
    trigger = o.choice("trigger", "激光和榴弹预瞄", 1, "常显|按住原版钩线"),
    beam = o.choice("beam", "激光反弹", 1, "开|关"),
    pull = o.choice("pull", "霰弹枪拉力", 1, "开|关"),
    preview = o.choice("preview", "榴弹预瞄", 1, "开|关"),
    fired = o.choice("fired", "已射出榴弹", 1, "自己|全部|关"),
    width = o.slider("width", "线宽", 2, 1, 8),
    bounces = o.slider("bounces", "反弹次数上限", 4, 0, 10),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    other = o.choice("other", "分身配色", 4, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local d = weave.draw
local batch = {}
local function flush()
    if #batch > 0 then d.sprites(batch) table.clear(batch) end
end
local function quad(x, y, w, h, angle, rgba)
    local n = #batch
    if n == 6144 then flush() n = 0 end
    batch[n + 1], batch[n + 2], batch[n + 3] = x, y, w
    batch[n + 4], batch[n + 5], batch[n + 6] = h, angle, rgba
end
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local function ring(x, y, r, size, color, n)
    local ax, ay = x + r, y
    for i = 1, n do
        local t = i * 6.2831853 / n
        local bx, by = x + math.cos(t) * r, y + math.sin(t) * r
        stroke(ax, ay, bx, by, size, color)
        ax, ay = bx, by
    end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end
-- 只有同队、可交互的角色才能成为碰撞目标。按起点到投影的距离选最近的。
local function closest(actors, me, x, y, ex, ey, radius)
    local vx, vy = ex - x, ey - y
    local length = vx*vx + vy*vy
    if length < 0.0001 or bit32.band(me[17], 4) ~= 0 then return end
    local best, which = 2, nil
    for i = 1, #actors, 18 do
        if actors[i] == me[1] or actors[i+14] ~= me[15] or bit32.band(actors[i+16],4) ~= 0 then continue end
        local ax, ay = actors[i+1] - x, actors[i+2] - y
        local u = math.clamp((ax*vx + ay*vy)/length, 0, 1)
        if u < best and (ax-u*vx)^2 + (ay-u*vy)^2 < radius*radius then best, which = u, i end
    end
    if which then return which, x+best*vx, y+best*vy end
end

local function bomb(x,y,dx,dy,k,v,t,life,c)
    local u = v*t
    local ax,ay = x+dx*u,y+dy*u+k*u*u/10000
    for i=1,120 do
        u = math.min(life,t+i*0.025)*v
        local r = weave.map.trace(ax,ay,x+dx*u,y+dy*u+k*u*u/10000,2)
        if not r[1] then return end
        stroke(ax,ay,r[2],r[3],cfg.width,c+176)
        ax,ay = r[2],r[3]
        if r[6]~=0 then return end
        if r[1]~=0 or t+i*0.025>=life then
            ring(ax,ay,8,cfg.width,c+232,16)
            ring(ax,ay,48,1,c+105,24)
            return
        end
    end
end
local function preview(id,active,team,t,c,conn)
    if id<0 then return end
    local a = weave.world.actor(id)
    if not a[1] then return end
    local x,y,w = a[2],a[3],a[8]
    if w~=2 and cfg.trigger==2 and (not weave.allowed("game.input") or not weave.game.hook_line(conn)) then return end
    local dx,dy = math.cos(a[6]),math.sin(a[6])
    if id==active then dx,dy = aim(a[6]) end
    if w==3 and cfg.preview==1 then
        bomb(x+21*dx,y+21*dy,dx,dy,t[7],t[8],0,math.clamp(t[9],0,3),c)
        return
    end
    if not (w==4 and cfg.beam==1 or w==2 and cfg.pull==1) then return end
    local left = math.clamp(t[10],1,8191)
    for bounce=0,math.min(cfg.bounces,t[11]) do
        local r = weave.map.trace(x,y,x+dx*left,y+dy*left,2)
        if not r[1] then return end
        local hit,hx,hy = closest(team,a,x,y,r[2],r[3],28)
        local ex,ey = hx or r[4],hy or r[5]
        stroke(x,y,ex,ey,cfg.width,c+167)
        local dist = math.sqrt((ex-x)^2+(ey-y)^2)
        if w==2 and dist>16 then
            local px,py = ex-dx*math.min(60,dist-10),ey-dy*math.min(60,dist-10)
            for side=-1,1,2 do
                stroke(px,py,px+dx*9+side*dy*6,py+dy*9-side*dx*6,cfg.width+1,0xFFCE5CE0)
            end
        end
        left -= dist+t[12]
        if hit then ring(ex,ey,12,cfg.width,c+225,18) end
        if hit or r[1]==0 or r[6]~=0 or dist<=0.1 or left<1 then return end
        x,y,dx,dy = ex,ey,r[7],r[8]
        quad(x,y,6,6,0.785,c+224)
    end
end
weave.on("world.after_foreground",function()
    local clock,t = weave.world.clock(),weave.world.tuning()
    if not clock[1] or not t[10] then return end
    local active,team = weave.game.local_id(),weave.world.actors()
    if cfg.scope~=3 then preview(clock[4],active,team,t,colors[cfg.color],0) end
    if cfg.scope~=1 then preview(clock[5],active,team,t,colors[cfg.other],1) end
    if cfg.fired~=3 then
        local p,shown = weave.world.objects(2),0
        for i=1,#p,12 do
            if p[i+6]~=3 then continue end
            local owner = p[i+7]
            if cfg.fired==1 and (owner<0 or (owner~=clock[4] and owner~=clock[5])) then continue end
            local elapsed = (clock[1]-1+clock[3]-p[i+5])/clock[2]
            if elapsed<0 or elapsed>=t[9] then continue end
            bomb(p[i+1],p[i+2],p[i+3],p[i+4],p[i+10],p[i+11],elapsed,t[9],0xFFC76600)
            shown += 1
            if shown>=8 then break end
        end
    end
    flush()
end)
