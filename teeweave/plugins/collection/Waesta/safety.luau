-- id=waesta.safety
-- name=Waesta 冻结与死亡格避险
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按住动作键时对比短程路径，危险时才尝试刹车、反向、跳跃或收钩。可选仅标记危险点。
-- usage=给「按住避险」绑定空闲键。仅有完整的安全候选轨迹时才调整输入。无法预知其他玩家的动作，不保证避开所有危险。
-- parameters=危险地块、前瞻步数、干预方式、允许使用跳跃、允许收钩、危险落点
-- tags=wc_avoid_freeze
-- permissions=game.input,game.control,game.bind
-- required=game.input,game.control,game.bind
-- actions=waesta.safety|按住避险

local o = weave.options
local cfg = {
    hazard = o.choice("hazard", "危险地块", 3, "冻结|死亡|两者"),
    steps = o.slider("steps", "前瞻步数", 12, 2, 50),
    style = o.choice("style", "干预方式", 1, "方向优先|跳跃优先|只收钩|只跳跃|只标记"),
    jump = o.choice("jump", "允许使用跳跃", 1, "开|关"),
    release = o.choice("release", "允许收钩", 1, "开|关"),
    mark = o.choice("mark", "危险落点", 1, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.control") then print("等待授权 game.control") return end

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
local held = false
local function release() held = false end
weave.on("control.lost",release)
weave.on("game.binding_lost",release)
weave.on("session.reset",release)
weave.on("game.binding",function(key,down)
    if key == "waesta.safety" then held = down end
end)

local previous,plan,danger
local masks = {2,4,6}
local function decide(s)
    local id = weave.game.local_id()
    local x,y = math.clamp(s[8],-4096,4096),math.clamp(s[9],-4096,4096)
    local dir,jump,hook = s[4],s[5]==1,s[6]==1
    local function trace(d,j,h)
        return weave.world.project(id,cfg.steps,d,j,h,x,y)
    end
    local base = trace(dir,jump,hook)
    danger = nil
    if #base == 0 or bit32.band(base[#base],masks[cfg.hazard]) == 0 then return end
    danger = {base[#base-8],base[#base-7]}
    if cfg.style == 5 then return end
    local function try(d,j,h)
        if d == dir and j == jump and h == hook then return end
        local path = trace(d,j,h)
        if #path == cfg.steps*9 and path[#path] <= 1 then return {d,j,h} end
    end
    local function goUp()
        if cfg.jump == 1 and not jump then return try(dir,true,hook) end
    end
    local function letGo()
        if cfg.release == 1 and hook then return try(dir,jump,false) end
    end
    if cfg.style == 3 then return letGo() end
    if cfg.style == 4 then return goUp() end
    if cfg.style == 2 then
        local q = goUp()
        if q then return q end
    end
    local a = weave.world.actor(id)
    if not a[1] then return end
    local reverse = if dir ~= 0 then -dir elseif a[4] > 0 then -1 else 1
    return try(0,jump,hook) or try(reverse,jump,hook) or letGo() or goUp()
end
weave.on("control.sample",function(s)
    if not held then previous,plan,danger = nil,nil,nil return end
    if not previous or previous[12] ~= s[12] or previous[1] ~= s[1] or previous[4] ~= s[4] or
        previous[5] ~= s[5] or previous[6] ~= s[6] then
        previous,plan = s,decide(s)
    end
    if not plan then return end
    if plan[1] ~= s[4] then weave.control.move(plan[1]) end
    if plan[2] ~= (s[5] == 1) then weave.control.jump(plan[2]) end
    if plan[3] ~= (s[6] == 1) then weave.control.hook(plan[3]) end
end)
weave.on("world.after_foreground",function()
    if held and cfg.mark == 1 and danger then
        ring(danger[1],danger[2],14,2,if plan then 0xFFBC67E2 else 0xFF4B6AE2,18)
        flush()
    end
end)
