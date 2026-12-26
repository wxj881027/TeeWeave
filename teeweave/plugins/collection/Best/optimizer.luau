-- id=best.optimizer
-- name=Best 原版渲染减负
-- version=1.1.0
-- default=0
-- category=画面与声音
-- description=可分别跳过原版粒子绘制、地图四边形和高细节图层。提供按帧耗时自动启停的模式。
-- usage=隐藏四边形可能漏掉地图作者绘制的路线标记，默认保留。只对主视角的原版地图渲染生效。自动模式参考游戏帧时间，回放变速期间请选始终。
-- parameters=生效条件、目标帧率、恢复等待 (ms)、原版粒子、地图四边形、高细节图层
-- tags=bc_optimizer
-- permissions=render.filter
-- required=render.filter

local o = weave.options
local cfg = {
    mode = o.choice("mode", "生效条件", 1, "始终|帧率偏低时"),
    fps = o.slider("fps", "目标帧率", 240, 30, 1500),
    delay = o.slider("delay", "恢复等待 (ms)", 1200, 300, 5000),
    particles = o.choice("particles", "原版粒子", 1, "隐藏|保留"),
    quads = o.choice("quads", "地图四边形", 2, "隐藏|保留"),
    detail = o.choice("detail", "高细节图层", 1, "隐藏|保留"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.filter") then print("等待授权 render.filter") return end

local cost,slow,recovered,busy = 0,0,0,false
weave.on("session.reset",function() cost,slow,recovered,busy = 0,0,0,false end)
weave.on("frame",function(dt)
    if cfg.mode==1 or dt<=0 or dt>=0.2 then return end
    cost += (dt-cost)*(1-math.exp(-5*dt))
    local ratio = cost*cfg.fps
    if ratio>1.05 then
        slow += dt
        recovered = 0
        if slow>0.24 then busy=true end
    elseif ratio<0.88 then
        recovered += dt
        slow = 0
        if recovered*1000>cfg.delay then busy=false end
    else
        recovered,slow = 0,0
    end
end)
weave.on("render.filters",function()
    if cfg.mode==2 and not busy then return end
    if cfg.particles==1 then weave.render.hide("particles") end
    if cfg.detail==1 then weave.render.hide("detail") end
    if cfg.quads==1 then weave.render.hide("quads") end
end)
