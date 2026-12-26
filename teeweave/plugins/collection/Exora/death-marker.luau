-- id=exora.death-marker
-- name=Exora 上次死亡落点
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=在世界内标出上次死亡地点的十字与脉冲光环。主身和分身分别记录。
-- usage=依赖可见的死亡事件。离开视野时不显示屏幕边缘箭头。
-- parameters=生效角色、保留秒数 (0 到换图)、半径、轮廓、主身、分身、不透明度 (%)
-- tags=xc_death_marker

local o = weave.options
local cfg = {
    duo = o.choice("duo", "生效角色", 1, "当前控制|本体和分身"),
    life = o.slider("life", "保留秒数 (0 到换图)", 35, 0, 240),
    radius = o.slider("radius", "半径", 16, 6, 46),
    shape = o.choice("shape", "轮廓", 1, "十字光环|十字|断环"),
    color = o.choice("color", "主身", 4, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    other = o.choice("other", "分身", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local marks={}
weave.on("session.reset",function() table.clear(marks) end)
weave.on("tick",function()
    local c=weave.world.clock()
    local ev=weave.world.objects(4)
    for i=1,#ev,4 do
        if ev[i]~=4 then continue end
        for conn=0,1 do
            local id=c[4+conn]
            if id and id>=0 and id==ev[i+3] then marks[conn]={id,ev[i+1],ev[i+2],time} end
        end
    end
end)
weave.on("world.after_foreground",function()
    local c=weave.world.clock()
    for conn,p in pairs(marks) do
        local elapsed=time-p[4]
        if c[4+conn]~=p[1] or cfg.life>0 and elapsed>=cfg.life then marks[conn]=nil continue end
        if cfg.duo==1 and c[6]~=conn then continue end
        local x,y,r=p[2],p[3],cfg.radius
        local fade=if cfg.life>0 then math.min(1,cfg.life-elapsed) else 1
        local color=colors[if conn==0 then cfg.color else cfg.other]+math.floor(2.55*cfg.alpha*fade)
        if cfg.shape~=3 then
            for _,s in ipairs({-1,1}) do quad(x,y,r*1.36,2.75,s*0.7854,color) end
        end
        r*=1+math.sin(elapsed*4)*0.1
        if cfg.shape==1 then ring(x,y,r,1.7,color,28)
        elseif cfg.shape==3 then
            for i=1,24 do
                if i%6<4 then
                    local t=i*math.pi/12+elapsed*0.3
                    quad(x+math.cos(t)*r,y+math.sin(t)*r,r*0.275,2.4,t+math.pi/2,color)
                end
            end
        end
    end
    flush()
end)
