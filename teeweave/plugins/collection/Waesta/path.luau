-- id=waesta.path
-- name=Waesta 移动路径预览
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=用独立角色核心预演接下来几步，落地处和冻结、死亡、传送、加速格有不同几何标记。也可以看其他玩家维持当前方向的估算路径。
-- usage=不模拟武器或其他角色施力。已冻结、正在牵引其他玩家时没有路径。特殊地块、调参区边界处结束。
-- parameters=角色范围、预览步数、最多角色、样式、预演输入、显示钩端点、线宽、不透明度 (%)、配色
-- tags=wc_predicted_path

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    ticks = o.slider("ticks", "预览步数", 20, 5, 64),
    limit = o.slider("limit", "最多角色", 12, 1, 32),
    dots = o.choice("dots", "样式", 1, "实线|轨迹点|虚线"),
    follow = o.choice("follow", "预演输入", 1, "沿用当前|松开方向|下一步跳跃"),
    hook = o.choice("hook", "显示钩端点", 1, "开|关"),
    width = o.slider("width", "线宽", 2, 1, 6),
    alpha = o.slider("alpha", "不透明度 (%)", 78, 8, 100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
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

local paths,controls,own,quota
local function sample(id,a,i,c)
    if quota <= 0 or #paths >= cfg.limit then return end
    local mine = id == own
    local raw = mine and #controls == 6
    local dir = if cfg.follow == 2 then 0 elseif raw then controls[1] else a[i+6]
    local jump = cfg.follow == 3 or raw and controls[2] == 1
    local hook = if raw then controls[3] == 1 else a[i+10] > 0
    local x,y = math.cos(a[i+5])*400,math.sin(a[i+5])*400
    if raw then x,y = controls[5],controls[6] end
    local steps = math.min(quota,cfg.ticks)
    quota -= steps
    local data = weave.world.project(id,steps,dir,jump,hook,math.clamp(x,-4096,4096),math.clamp(y,-4096,4096))
    if #data > 0 then paths[#paths+1] = {id,a[i+1],a[i+2],data} end
end
weave.on("session.reset", function() paths = nil end)
weave.on("tick",function()
    paths,controls,own,quota = {},weave.game.controls(),weave.game.local_id(),768
    each(sample)
end)
weave.on("world.after_foreground",function()
    if not paths then return end
    local alpha = math.floor(cfg.alpha*2.55)
    for _,row in ipairs(paths) do
        local id,x,y,a = row[1],row[2],row[3],row[4]
        local col = if id == own then colors[cfg.color] else 0xDACDFE00
        local ground = true
        for i = 1,#a,9 do
            local u,v,flags = a[i],a[i+1],a[i+8]
            local nextGround = bit32.band(flags,1) == 1
            if cfg.dots == 2 then quad(u,v,cfg.width*1.4,cfg.width*1.4,0.7854,col+alpha)
            elseif cfg.dots == 1 or i%2 == 1 then stroke(x,y,u,v,cfg.width,col+alpha) end
            if not ground and nextGround then quad(u,v+14,15,2,0,col+alpha) end
            if flags >= 2 then
                local rgb = if bit32.band(flags,4) ~= 0 then 0xFF315700 elseif bit32.band(flags,2) ~= 0 then 0x44BCFF00 else 0xFFBE6100
                ring(u,v,9,2,rgb+alpha,14)
            end
            if cfg.hook == 1 and a[i+5] == 5 and i+9 > #a then stroke(u,v,a[i+6],a[i+7],1,col+math.floor(alpha*0.52)) end
            x,y,ground = u,v,nextGround
        end
    end
    flush()
end)
