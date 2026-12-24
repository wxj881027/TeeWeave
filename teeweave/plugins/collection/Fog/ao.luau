-- id=fog.ao
-- name=Fog 墙角柔光遮蔽
-- version=1.0.0
-- default=0

-- 对墙壁附近的空气格绘制衰减边缘，使墙角比单边更深。使用地图分块批次缓存。
local o = weave.options
local cfg = {
    width = o.slider("width", "阴影宽度", 9, 2, 16),
    strength = o.slider("strength", "暗度 (%)", 42, 5, 82),
    tint = o.choice("tint", "色调", 1, "冷灰|暖褐|墨黑"),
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

local tint={0x0C132500,0x2B171100,0}
local function build(x,y)
    local cells=weave.map.region(x-1,y-1,16,16,0)
    local quads={}
    if #cells<256 then return quads end
    local function wall(k)
        local tile=cells[k]%256
        return tile==1 or tile==3
    end
    for j=0,13 do
        for i=0,13 do
            local k=i+18+j*16
            if wall(k) then continue end
            local cx,cy=(x+i)*32+16,(y+j)*32+16
            -- 最密的棋盘格中有 392 条边，每条边只提交两层。
            for s=-1,1,2 do
                for step=1,2 do
                    local width=if step==1 then cfg.width else cfg.width*0.43
                    local c=tint[cfg.tint]+math.floor(cfg.strength*(if step==1 then 0.83 else 1.6))
                    local offset=(16-width/2)*s
                    if wall(k+s) then push(quads,cx+offset,cy,width,32,0,c) end
                    if wall(k+16*s) then push(quads,cx,cy+offset,32,width,0,c) end
                end
            end
        end
    end
    return quads
end
weave.on("world.after_background",function()
    visible(cfg.width*10000+cfg.tint*100+cfg.strength,build)
end)
