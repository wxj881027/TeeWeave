-- id=best.camera
-- name=Best 镜头按键
-- version=2.0.0
-- default=0
-- category=镜头
-- description=用按键细调世界相机缩放，旁观时按方向键平移。松开方向键保留偏移，回到角色时复原。
-- usage=分别给需要的动作绑定空闲键。缩放受服务器规则限制，镜头平移仅在旁观时生效。回正清除偏移，恢复缩放回到初始倍率。
-- parameters=开启分档缩放、每档缩放 (千分比)、过渡时间 (毫秒)、立即反向、开启旁观方向键、移动速度、平滑程度、最大偏移、跟随缩放
-- tags=bc_extend_zoom bc_freeview_numpad 分档缩放 旁观方向键镜头 best.fine-zoom best.freeview
-- permissions=game.bind,camera.control
-- required=game.bind,camera.control
-- actions=best.in|放大,best.out|缩小,best.reset|恢复缩放,best.left|镜头向左,best.right|镜头向右,best.up|镜头向上,best.down|镜头向下,best.center|镜头回正
-- groups=zoom_on|分档缩放,move_on|旁观方向键
-- conflicts=best.fine-zoom,best.freeview
-- imports=best.fine-zoom|step|zoom_step,best.fine-zoom|time|zoom_time,best.fine-zoom|reverse|zoom_reverse,best.freeview|speed|move_speed,best.freeview|smooth|move_smooth,best.freeview|limit|move_limit,best.freeview|zoom|move_zoom

local o = weave.options
local cfg = {
    zoom_on = o.choice("zoom_on", "开启分档缩放", 1, "开|关"),
    zoom_step = o.slider("zoom_step", "每档缩放 (千分比)", 50, 10, 350),
    zoom_time = o.slider("zoom_time", "过渡时间 (毫秒)", 140, 0, 1000),
    zoom_reverse = o.choice("zoom_reverse", "立即反向", 1, "开|关"),
    move_on = o.choice("move_on", "开启旁观方向键", 1, "开|关"),
    move_speed = o.slider("move_speed", "移动速度", 420, 1, 1800),
    move_smooth = o.slider("move_smooth", "平滑程度", 25, 0, 100),
    move_limit = o.slider("move_limit", "最大偏移", 1800, 32, 2048),
    move_zoom = o.choice("move_zoom", "跟随缩放", 1, "开|关"),
}
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local zoom, move = {}, {}
local groups = {zoom = zoom, move = move}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)


local target, current = 1, 1
local held = {}
local px, py, vx, vy = 0, 0, 0, 0
local function reset()
    table.clear(held)
    px, py, vx, vy = 0, 0, 0, 0
end
weave.on("session.reset", function()
    reset()
    target, current = 1, 1
end)
weave.on("game.binding_lost", reset)
weave.on("options.changed", function(key)
    if key == "move_on" then reset() end
    if key == "zoom_on" then target, current = 1, 1 end
end)
weave.on("game.binding", function(key, down)
    if move.on == 1 then
        if key == "best.center" and down then reset() return end
        if key == "best.left" or key == "best.right" or key == "best.up" or key == "best.down" then
            held[key] = if down then 1 else 0
            return
        end
    end
    if zoom.on ~= 1 or not down then return end
    if key == "best.reset" then target = 1 return end
    if key ~= "best.in" and key ~= "best.out" then return end
    local dir = if key == "best.in" then -1 else 1
    if (target-current)*dir < 0 and zoom.reverse == 1 then target = current end
    target = math.clamp(target*(1+zoom.step/1000)^dir,0.25,4)
end)
weave.on("camera.update", function(_, _, scale, spec, dt)
    if zoom.on == 1 and (current ~= 1 or target ~= 1) then
        current += (target-current)*(if zoom.time == 0 then 1 else 1-math.exp(-math.max(0,dt)*4600/zoom.time))
        if math.abs(current-target) < 0.0003 then current = target end
        weave.camera.zoom(current)
    end
    -- 旁观时没有角色输入采样，按键释放和焦点丢失由绑定事件单独通知。
    if move.on ~= 1 then return end
    if not spec then reset() return end
    local x = (held["best.right"] or 0)-(held["best.left"] or 0)
    local y = (held["best.down"] or 0)-(held["best.up"] or 0)
    local speed = move.speed*(if move.zoom == 1 then scale else 1)/math.max(1,math.sqrt(x*x+y*y))
    local delta = math.clamp(dt,0,0.08)
    local k = if move.smooth == 0 then 1 else 1-math.exp(-delta*360/move.smooth)
    vx += (x*speed-vx)*k
    vy += (y*speed-vy)*k
    px = math.clamp(px+vx*delta,-move.limit,move.limit)
    py = math.clamp(py+vy*delta,-move.limit,move.limit)
    if px ~= 0 or py ~= 0 then weave.camera.pan(px,py) end
end)
