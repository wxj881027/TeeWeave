-- id=qm.cinema
-- name=Qm 旁观平滑镜头
-- version=1.0.0
-- default=0
-- permissions=camera.control

-- 平滑自由旁观镜头移动。遇到瞬移、切换连接或离开旁观时重新定位。
-- 操作 对旁观画面生效，服务器快照范围保持原值。
local o = weave.options
local cfg = {
    smooth = o.slider("smooth", "平滑程度", 80, 0, 100),
    limit = o.slider("limit", "瞬移阈值", 950, 128, 4000),
    mode = o.choice("mode", "场景", 1, "游戏与回放|仅回放|仅游戏"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local px,py,conn
weave.on("session.reset", function() px = nil end)
weave.on("camera.update", function(x,y,zoom,spec,dt)
    local c = weave.world.clock()
    if not spec or (cfg.mode == 2 and c[7] == 0) or (cfg.mode == 3 and c[7] ~= 0) then px = nil return end
    if not px or conn ~= c[6] or (x-px)^2+(y-py)^2 > (cfg.limit*zoom)^2 then px,py,conn = x,y,c[6] end
    local k = if cfg.smooth == 0 then 1 else 1-math.exp(-math.clamp(dt,0,0.2)*320/cfg.smooth)
    px += (x-px)*k
    py += (y-py)*k
    weave.camera.center(px,py)
end)
