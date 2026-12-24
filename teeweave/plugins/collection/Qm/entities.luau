-- id=qm.entities
-- name=Qm 危险区着色
-- version=1.0.0
-- default=0

-- 在游戏画面中独立标出危险格、传送、停止器与开关区域。按类别调整覆盖颜色的透明度。
-- 操作 颜色叠加在原图之上，不更改原实体层透明度。
local o = weave.options
local cfg = {
    death = o.slider("death", "死亡格 (%)", 30, 0, 100),
    ice = o.slider("ice", "冻结 (%)", 26, 0, 100),
    thaw = o.slider("thaw", "解冻 (%)", 20, 0, 100),
    deep = o.slider("deep", "深冻与活冻 (%)", 36, 0, 100),
    tele = o.slider("tele", "传送 (%)", 24, 0, 100),
    cp = o.slider("cp", "检查点 (%)", 29, 0, 100),
    switch = o.slider("switch", "开关与停止器 (%)", 18, 0, 100),
    style = o.choice("style", "填充", 1, "整格|内缩|中心菱形"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

-- 每块 14×14，外围多读一圈。镜头微移时不重复构建，缓存按地图和选项失效。
local page, serial, age, current = {}, 0, 0, ""
local function clear()
    for _,p in pairs(page) do if p.allocated then weave.draw.release(p.id) end end
    table.clear(page)
    serial,age = 0,0
end
weave.on("session.reset", clear)
weave.on("game.map_ready", clear)
local function visible(style, drawBlock)
    if style ~= current then clear() current = style end
    local rect = weave.world.bounds()
    if not rect[1] then return end
    local cx,cy = math.floor((rect[1]+rect[3])/896),math.floor((rect[2]+rect[4])/896)
    age += 1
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
    if tt == 29 or tt == 30 then return 0xFED76500,cfg.cp end
    if tt ~= 0 then return 0xA769FF00,cfg.tele end
    if g == 2 or f == 2 then return 0xFC2B5500,cfg.death end
    if g == 9 or f == 9 or sw == 9 then return 0x348FFF00,cfg.ice end
    if g == 12 or f == 12 or sw == 12 or g == 144 or f == 144 or sw == 144 then return 0x6F51FF00,cfg.deep end
    if g == 11 or f == 11 or g == 13 or f == 13 or g == 145 or f == 145 then return 0x33FB9800,cfg.thaw end
    if sw ~= 0 or (g >= 60 and g <= 62) or (f >= 60 and f <= 62) then return 0xFFAA5500,cfg.switch end
end
local function chunk(left,top)
    local a,b = weave.map.region(left,top,14,14,0),weave.map.region(left,top,14,14,1)
    local list = {}
    local size = if cfg.style == 1 then 32 elseif cfg.style == 2 then 27 else 15
    for i,value in ipairs(a) do
        local rgb,opacity = color(value,b[i]%256)
        if rgb and opacity > 0 then
            local x,y = left+(i-1)%14,top+math.floor((i-1)/14)
            push(list, x*32+16, y*32+16, size, size, if cfg.style == 3 then 0.785398 else 0, rgb+math.floor(opacity*2.55))
        end
    end
    return list
end
weave.on("world.after_foreground", function()
    local key = cfg.style
    for _,k in ipairs({"death","ice","thaw","deep","tele","cp","switch"}) do key = key*101 + cfg[k] end
    visible(key,chunk)
end)
