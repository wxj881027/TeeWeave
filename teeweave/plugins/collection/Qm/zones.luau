-- id=qm.zones
-- name=Qm 危险区和调参区着色
-- version=2.0.0
-- default=0
-- category=地图
-- description=按类别标记死亡、冻结、传送、停止器与开关，按编号给调参区着色或描边。
-- usage=两层可以独立关闭。危险区透明度调为零可隐藏对应类别。调参区可指定编号或只显示边界。缩放、换图或改色后按可见范围逐块生成。
-- parameters=开启危险区着色、死亡格 (%)、冻结 (%)、解冻 (%)、深冻与活冻 (%)、传送 (%)、检查点 (%)、开关与停止器 (%)、填充、开启调参区着色、指定编号，0 为全部、图形、边界宽度、填色不透明度 (%)、色相偏移
-- tags=qm_entity_motion_level qm_show_tune_zone_colors 危险区着色 调参区着色 qm.entities qm.tune-zones
-- groups=danger_on|危险区着色,tune_on|调参区着色
-- conflicts=qm.entities,qm.tune-zones
-- imports=qm.entities|death|danger_death,qm.entities|ice|danger_ice,qm.entities|thaw|danger_thaw,qm.entities|deep|danger_deep,qm.entities|tele|danger_tele,qm.entities|cp|danger_cp,qm.entities|switch|danger_switch,qm.entities|style|danger_style,qm.tune-zones|zone|tune_zone,qm.tune-zones|form|tune_form,qm.tune-zones|width|tune_width,qm.tune-zones|alpha|tune_alpha,qm.tune-zones|phase|tune_phase

local o = weave.options
local cfg = {
    danger_on = o.choice("danger_on", "开启危险区着色", 1, "开|关"),
    danger_death = o.slider("danger_death", "死亡格 (%)", 30, 0, 100),
    danger_ice = o.slider("danger_ice", "冻结 (%)", 26, 0, 100),
    danger_thaw = o.slider("danger_thaw", "解冻 (%)", 20, 0, 100),
    danger_deep = o.slider("danger_deep", "深冻与活冻 (%)", 36, 0, 100),
    danger_tele = o.slider("danger_tele", "传送 (%)", 24, 0, 100),
    danger_cp = o.slider("danger_cp", "检查点 (%)", 29, 0, 100),
    danger_switch = o.slider("danger_switch", "开关与停止器 (%)", 18, 0, 100),
    danger_style = o.choice("danger_style", "填充", 1, "整格|内缩|中心菱形"),
    tune_on = o.choice("tune_on", "开启调参区着色", 1, "开|关"),
    tune_zone = o.slider("tune_zone", "指定编号，0 为全部", 0, 0, 255),
    tune_form = o.choice("tune_form", "图形", 1, "填色与边界|只画边界|只填色"),
    tune_width = o.slider("tune_width", "边界宽度", 2, 1, 6),
    tune_alpha = o.slider("tune_alpha", "填色不透明度 (%)", 24, 1, 100),
    tune_phase = o.slider("tune_phase", "色相偏移", 0, 0, 359),
}

local danger, tune = {}, {}
local groups = {danger = danger, tune = tune}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)


local serial = 0
danger.page, danger.age = {}, 0
tune.page, tune.age = {}, 0
local function clear(layer)
    for _, p in pairs(layer.page) do
        if p.allocated then weave.draw.release(p.id) end
    end
    table.clear(layer.page)
    layer.age = 0
end
local function reset()
    clear(danger)
    clear(tune)
    serial = 0
end
weave.on("session.reset", reset)
weave.on("game.map_ready", reset)
weave.on("options.changed", function(key)
    if string.match(key, "^danger_") then clear(danger) end
    if string.match(key, "^tune_") then clear(tune) end
end)
-- 两层在不同阶段绘制，共用缓存编号。逐层失效，切换危险格样式不会清掉调参区。
local function visible(layer, drawBlock)
    if layer.on ~= 1 then return end
    local page = layer.page
    local rect = weave.world.bounds()
    if not rect[1] then return end
    local cx,cy = math.floor((rect[1]+rect[3])/896),math.floor((rect[2]+rect[4])/896)
    layer.age += 1
    local age = layer.age
    local quota = 7
    for key,p in pairs(page) do
        if p.age < age-4 then
            if p.allocated then weave.draw.release(p.id) end
            page[key] = nil
        end
    end
    for yy = math.max(cy-4, math.floor(rect[2]/448)), math.min(cy+4, math.floor(rect[4]/448)) do
        for xx = math.max(cx-6, math.floor(rect[1]/448)), math.min(cx+6, math.floor(rect[3]/448)) do
            local key = yy*131072+xx
            local p = page[key]
            if not p and quota > 0 then
                serial += 1
                quota -= 1
                local geometry = drawBlock(xx*14, yy*14)
                p = {id=serial, age=age, empty=#geometry==0}
                if not p.empty then
                    p.allocated = weave.draw.cache(p.id, geometry)
                    if not p.allocated then p.fallback = geometry end
                end
                page[key] = p
            end
            if p then
                p.age = age
                if p.fallback then weave.draw.sprites(p.fallback)
                elseif p.allocated and not weave.draw.cached(p.id) then page[key] = nil end
            end
        end
    end
end
local function push(a,x,y,w,h,angle,c)
    local n = #a
    a[n+1],a[n+2],a[n+3],a[n+4],a[n+5],a[n+6] = x,y,w,h,angle,c
end
local function color(v,sw)
    local g,f,tt = v%256,bit32.extract(v,8,8),bit32.extract(v,16,8)
    if tt == 29 or tt == 30 then return 0xFED76500,danger.cp end
    if tt ~= 0 then return 0xA769FF00,danger.tele end
    if g == 2 or f == 2 then return 0xFC2B5500,danger.death end
    if g == 9 or f == 9 or sw == 9 then return 0x348FFF00,danger.ice end
    if g == 12 or f == 12 or sw == 12 or g == 144 or f == 144 or sw == 144 then return 0x6F51FF00,danger.deep end
    if g == 11 or f == 11 or g == 13 or f == 13 or g == 145 or f == 145 then return 0x33FB9800,danger.thaw end
    if sw ~= 0 or (g >= 60 and g <= 62) or (f >= 60 and f <= 62) then return 0xFFAA5500,danger.switch end
end
local function chunk(left,top)
    local a,b = weave.map.region(left,top,14,14,0),weave.map.region(left,top,14,14,1)
    local list = {}
    local size = if danger.style == 1 then 32 elseif danger.style == 2 then 27 else 15
    for i,value in ipairs(a) do
        local rgb,opacity = color(value,b[i]%256)
        if rgb and opacity > 0 then
            local x,y = left+(i-1)%14,top+math.floor((i-1)/14)
            push(list, x*32+16, y*32+16, size, size, if danger.style == 3 then 0.785398 else 0, rgb+math.floor(opacity*2.55))
        end
    end
    return list
end
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end

local function build(x,y)
    local p = weave.map.region(x-1,y-1,16,16,3)
    local quads = {}
    if #p < 256 then return quads end
    for j=0,13 do
        for i=0,13 do
            local k = j*16+i+18
            local zone = p[k]%256
            if zone==0 or tune.zone>0 and tune.zone~=zone then continue end
            local cx,cy = (x+i)*32+16,(y+j)*32+16
            local rgb = hue(zone*0.61803399+tune.phase/360)
            if tune.form~=2 then push(quads,cx,cy,32,32,0,rgb+math.floor(tune.alpha*2.55)) end
            if tune.form~=3 then
                for s=-1,1,2 do
                    if p[k+s]%256~=zone then push(quads,cx+s*(16-tune.width/2),cy,tune.width,32,0,rgb+218) end
                    if p[k+s*16]%256~=zone then push(quads,cx,cy+s*(16-tune.width/2),32,tune.width,0,rgb+218) end
                end
            end
        end
    end
    return quads
end
weave.on("world.after_background", function() visible(tune, build) end)
weave.on("world.after_foreground", function() visible(danger, chunk) end)
