-- id=tater.outline
-- name=Tater 地图边界描线
-- version=1.1.0
-- default=0
-- category=地图
-- description=给实体墙、禁钩墙、冻结、解冻、死亡和传送区域描外轮廓，自动拼接相邻格子。
-- usage=选择需要描边的格子类型，再调整线宽和配色。相邻同类格子的公共边不重复绘制。
-- parameters=墙体、冻结与解冻、传送区、死亡区、线宽、不透明度 (%)、色板
-- tags=tc_outline

local o = weave.options
local cfg = {
    solid = o.choice("solid", "墙体", 1, "区分可钩和禁钩|统一描线|关"),
    ice = o.choice("ice", "冻结与解冻", 1, "开|关"),
    tele = o.choice("tele", "传送区", 1, "开|关"),
    kill = o.choice("kill", "死亡区", 1, "开|关"),
    width = o.slider("width", "线宽", 2, 1, 12),
    alpha = o.slider("alpha", "不透明度 (%)", 72, 1, 100),
    scheme = o.choice("scheme", "色板", 1, "经典|柔彩|单色"),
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
local palettes = {
    {0xFFD57C00,0xDC8F5500,0x79C6FF00,0x9CF8BC00,0xFF4B7400,0xD2A4FF00},
    {0xF8F4DA00,0xD9E3F300,0xA8E1ED00,0xB3F3E100,0xEC8C9200,0xC5C1FF00},
}
local function classify(cell)
    local front = bit32.extract(cell,8,8)
    local game, tt = cell%256,bit32.extract(cell,16,8)
    if cfg.ice == 1 then
        if game == 9 or game == 12 or game == 144 or front == 9 or front == 12 or front == 144 then return 3 end
        if game == 11 or game == 13 or game == 145 or front == 11 or front == 13 or front == 145 then return 4 end
    end
    if cfg.kill == 1 and (game == 2 or front == 2) then return 5 end
    if cfg.tele == 1 and tt ~= 0 then return 6 end
    if cfg.solid ~= 3 then
        if game == 1 then return 1 end
        if game == 3 then return 3 - cfg.solid end
    end
    return 0
end
local function chunk(left,top)
    local data = weave.map.region(left-1,top-1,16,16,0)
    for i,cell in ipairs(data) do data[i] = classify(cell) end
    local quads,w = {},cfg.width
    for y=1,14 do
        for x=1,14 do
            local i = y*16+x+1
            local kind = data[i]
            if not kind or kind == 0 then continue end
            local xx,yy = (left+x)*32-16,(top+y)*32-16
            local color = (if cfg.scheme == 3 then 0xFBF4FF00 else palettes[cfg.scheme][kind])+math.floor(cfg.alpha*2.55)
            if data[i-1] ~= kind then push(quads,xx-16+w/2,yy,w,32,0,color) end
            if data[i+1] ~= kind then push(quads,xx+16-w/2,yy,w,32,0,color) end
            if data[i-16] ~= kind then push(quads,xx,yy-16+w/2,32,w,0,color) end
            if data[i+16] ~= kind then push(quads,xx,yy+16-w/2,32,w,0,color) end
        end
    end
    return quads
end
weave.on("world.after_foreground", function()
    visible(cfg.solid+cfg.ice*4+cfg.tele*16+cfg.kill*64+cfg.width*256+cfg.alpha*4096+cfg.scheme*524288,chunk)
end)
