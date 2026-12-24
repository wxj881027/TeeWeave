-- id=qm.tune-zones
-- name=Qm 调参区着色
-- version=1.0.0
-- default=0

-- 同一编号的调参区使用一致的色相。可单独指定一个区域，只画不同调参区之间的边线。
local o = weave.options
local cfg = {
    zone = o.slider("zone", "指定编号，0 为全部", 0, 0, 255),
    form = o.choice("form", "图形", 1, "填色与边界|只画边界|只填色"),
    width = o.slider("width", "边界宽度", 2, 1, 6),
    alpha = o.slider("alpha", "填色不透明度 (%)", 24, 1, 100),
    phase = o.slider("phase", "色相偏移", 0, 0, 359),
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
            if zone==0 or cfg.zone>0 and cfg.zone~=zone then continue end
            local cx,cy = (x+i)*32+16,(y+j)*32+16
            local rgb = hue(zone*0.61803399+cfg.phase/360)
            if cfg.form~=2 then push(quads,cx,cy,32,32,0,rgb+math.floor(cfg.alpha*2.55)) end
            if cfg.form~=3 then
                for s=-1,1,2 do
                    if p[k+s]%256~=zone then push(quads,cx+s*(16-cfg.width/2),cy,cfg.width,32,0,rgb+218) end
                    if p[k+s*16]%256~=zone then push(quads,cx,cy+s*(16-cfg.width/2),32,cfg.width,0,rgb+218) end
                end
            end
        end
    end
    return quads
end
weave.on("world.after_background",function()
    visible(table.concat({cfg.zone,cfg.form,cfg.width,cfg.alpha,cfg.phase},"/"),build)
end)
