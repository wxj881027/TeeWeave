-- id=best.freeview
-- name=Best 旁观方向键镜头
-- version=1.0.0
-- default=0
-- permissions=game.input,camera.control

-- 旁观时使用四个动作键加速、减速和平移镜头。松开保留偏移，回到角色时复原。
-- 操作 分别绑定 +tw_action best.left、best.right、best.up、best.down，best.center 回正。每个动作都需要 +tw_action 前缀。不会重写原版小键盘绑定。
local o = weave.options
local cfg = {
    speed = o.slider("speed", "移动速度", 420, 1, 1800),
    smooth = o.slider("smooth", "平滑程度", 25, 0, 100),
    limit = o.slider("limit", "最大偏移", 1800, 32, 2048),
    zoom = o.choice("zoom", "跟随缩放", 1, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local held = {}
local px,py,vx,vy = 0,0,0,0
local function reset()
    table.clear(held)
    px,py,vx,vy = 0,0,0,0
end
weave.on("session.reset",reset)
weave.on("game.action",function(key,down)
    if key == "best.center" and down then reset() return end
    if key == "best.left" or key == "best.right" or key == "best.up" or key == "best.down" then
        held[key] = if down then 1 else 0
    end
end)
weave.on("camera.update",function(_,_,zoom,spec,dt)
    if not spec or #weave.game.controls() == 0 then reset() return end
    local x = (held["best.right"] or 0)-(held["best.left"] or 0)
    local y = (held["best.down"] or 0)-(held["best.up"] or 0)
    local speed = cfg.speed*(if cfg.zoom == 1 then zoom else 1)/math.max(1,math.sqrt(x*x+y*y))
    local delta = math.clamp(dt,0,0.08)
    local k = if cfg.smooth == 0 then 1 else 1-math.exp(-delta*360/cfg.smooth)
    vx += (x*speed-vx)*k
    vy += (y*speed-vy)*k
    px = math.clamp(px+vx*delta,-cfg.limit,cfg.limit)
    py = math.clamp(py+vy*delta,-cfg.limit,cfg.limit)
    if px ~= 0 or py ~= 0 then weave.camera.pan(px,py) end
end)
