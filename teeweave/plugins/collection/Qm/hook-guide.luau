-- id=qm.hook-guide
-- name=Qm 钩线落点
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=沿瞄准方向查询钩墙、禁钩墙、钩传送门与可交互角色，分别着色。
-- usage=默认薄荷色可钩、红色不可钩或达到最大长度、琥珀色角色、紫色钩传送门。路径止于第一个传送口。读取按住原版辅助线的状态需要输入权限。对应配色可填 wall=00FFCC|miss=FF5555|tee=FFCC00|tele=DD88FF|tip=FFFFFF ，清空可恢复默认。填好后点「应用」。
-- parameters=显示时机、按住辅助线时、线宽、线型、端点半径、不透明度 (%)
-- tags=qm_hook_coll_pressed_custom
-- permissions=game.input
-- texts=normal|平时配色,pressed|按住钩线时的配色
-- groups=when|显示条件,width|线条和端点
-- needs=highlight|game.input

local o = weave.options
local cfg = {
    when = o.choice("when", "显示时机", 1, "始终|只在出钩时|收钩时|按住辅助线时"),
    highlight = o.choice("highlight", "按住辅助线时", 2, "原配色|反色|自选配色"),
    width = o.slider("width", "线宽", 2, 1, 8),
    pattern = o.choice("pattern", "线型", 1, "实线|虚线|流动点"),
    tip = o.slider("tip", "端点半径", 6, 0, 24),
    alpha = o.slider("alpha", "不透明度 (%)", 76, 5, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local defaults = {
    normal = {wall=0x62FFBC00,miss=0xFF496800,tee=0xFFC56500,tele=0xC9A0FF00,tip=-1},
    pressed = {wall=0x00FFCC00,miss=0xFF555500,tee=0xFFCC0000,tele=0xDD88FF00,tip=0xFFFFFF00},
}
local palettes = {}
local function parse(key, value)
    local t = table.clone(defaults[key])
    if value == "" then return t end
    for pair in string.gmatch(value .. "|", "([^|]*)|") do
        local k, hex = string.match(pair, "^([a-z]+)=(%x%x%x%x%x%x)$")
        if not k or not t[k] then return end
        t[k] = tonumber(hex,16)*256
    end
    return t
end
for key, value in pairs(defaults) do palettes[key] = parse(key,weave.storage.read(key) or "") or value end
weave.on("options.text", function(key,value)
    if not defaults[key] then return end
    local nextValue = if value=="-" then "" else value
    local p = parse(key,nextValue)
    if not p then print("请填 wall、miss、tee、tele、tip 和六位颜色") return end
    if weave.storage.write(key,nextValue) then palettes[key]=p print("已更新",key) end
end)
local input = weave.allowed("game.input")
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
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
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
local function hook(me)
    local dx, dy = aim(me[6])
    local tune, phys = weave.world.tuning(), weave.world.physics()
    local len = math.clamp(tune[2], 0, 8192)
    local origin = math.min(len, 1.5 * phys[1])
    local x, y = me[2]+dx*origin, me[3]+dy*origin
    local ray = weave.map.trace(x, y, me[2]+dx*len, me[3]+dy*len, 1)
    if not ray[1] then return end
    if phys[7] > 0 and bit32.band(me[17], 64) == 0 then
        local a = weave.world.actors()
        local i, hx, hy = closest(a,me,x,y,ray[2],ray[3],phys[1]+2)
        if i then return hx, hy, 4, a[i+1], a[i+2] end
    end
    return ray[2], ray[3], ray[1]
end
weave.on("world.after_foreground", function()
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] or (cfg.when == 2 and a[11] <= 0) or (cfg.when == 3 and a[11] > 0) then return end
    local pressed = input and weave.game.hook_line(weave.game.connection())
    if cfg.when == 4 and not pressed then return end
    local hx, hy, kind = hook(a)
    if not hx then return end
    local p = if pressed and cfg.highlight==3 then palettes.pressed else palettes.normal
    local rgb = if kind == 1 then p.wall elseif kind == 4 then p.tee elseif kind == 15 then p.tele else p.miss
    if pressed and cfg.highlight==2 then rgb=0xFFFFFF00-rgb end
    local alpha = math.floor(cfg.alpha * 2.55)
    local color = rgb + alpha
    local tip = if p.tip<0 then color else p.tip+alpha
    local x,y = a[2],a[3]
    local len = math.sqrt((hx-x)^2+(hy-y)^2)
    if cfg.pattern == 1 then
        stroke(x,y,hx,hy,cfg.width,color)
    elseif len > 1 then
        local dx,dy = (hx-x)/len,(hy-y)/len
        for offset = if cfg.pattern == 2 then 0 else time*70%15, len, 15 do
            local to = math.min(len,offset + (if cfg.pattern == 2 then 9 else cfg.width))
            stroke(x+dx*offset,y+dy*offset,x+dx*to,y+dy*to,cfg.width,color)
        end
    end
    if cfg.tip > 0 then ring(hx,hy,cfg.tip,cfg.width,tip,16) end
    flush()
end)
