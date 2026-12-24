-- id=entity.zoom-follow
-- name=Entity 缩放跟随
-- version=1.0.0
-- default=0
-- permissions=camera.control

-- 缩放时调整动态镜头的跟随距离，让角色在画面中的相对偏移更稳定。
local o = weave.options
local cfg = {
    strength = o.slider("strength", "跟随补偿 (%)", 100, 0, 100),
    cap = o.slider("cap", "最大补偿距离", 280, 32, 800),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

weave.on("camera.update", function(x,y,zoom,spec)
    if spec or math.abs(zoom-1) < 0.001 then return end
    local me = weave.world.actor(weave.game.local_id())
    if not me[1] then return end
    local dx,dy = x-me[2],y-me[3]
    local k = cfg.strength*0.01*(zoom-1)
    local distance = math.sqrt(dx*dx+dy*dy)*math.abs(k)
    if distance > cfg.cap then k *= cfg.cap/distance end
    weave.camera.center(x+dx*k, y+dy*k)
end)
