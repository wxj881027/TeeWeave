-- id=fog.wall-shadow
-- name=Fog 墙边投影
-- version=1.0.0
-- default=0

-- 按脚下、两侧和头顶距实心墙的距离贴出柔软阴影。靠墙越近，阴影越短越深。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    reach = o.slider("reach", "投影距离", 86, 24, 200),
    tone = o.choice("tone", "阴影颜色", 1, "墨黑|靛蓝|深棕"),
    alpha = o.slider("alpha", "不透明度 (%)", 60, 5, 100),
    walls = o.choice("walls", "投影表面", 2, "地面|地面和墙|加天花板"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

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
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if cfg.scope == 2 and not own or cfg.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end

local directions={{0,1},{-1,0},{1,0},{0,-1}}
local inks={0x00000000,0x060C2B00,0x26141100}
local shown
local function shadow(_,a,i)
    if shown>=24 then return end
    shown+=1
    local x,y=a[i+1],a[i+2]
    for k=1,if cfg.walls==1 then 1 elseif cfg.walls==2 then 3 else 4 do
        local dx,dy=directions[k][1],directions[k][2]
        local p=weave.map.trace(x,y,x+dx*cfg.reach,y+dy*cfg.reach,0)
        if not p[1] or p[1]==0 then continue end
        local distance=math.sqrt((p[2]-x)^2+(p[3]-y)^2)
        local cover=1-distance/cfg.reach
        if cover<=0 then continue end
        for j=1,5 do
            local width=math.max(2,48-6*j-14*cover)
            local depth=(2.6-0.32*j)*(1+0.4*cover)
            quad(p[2]-dx*(0.5+j),p[3]-dy*(0.5+j),width,depth,dx*1.5707963,
                inks[cfg.tone]+math.floor(cover*cfg.alpha*(1.9-0.3*j)))
        end
    end
end
weave.on("world.before_players",function() shown=0 each(shadow) flush() end)
