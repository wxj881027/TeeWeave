-- id=qm.pause-fade
-- name=Qm 暂停角色淡化
-- version=1.1.0
-- default=0
-- category=外观
-- description=按暂停角色的中心和四角采样地图，降低危险区域内暂停角色的原有不透明度。
-- usage=只作用于地图中的暂停角色。不会隐藏名字、计分板或回放幽灵。
-- parameters=保留原透明度 (%)、区域、检测范围
-- tags=qm_paused_spectator_fade
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    alpha = o.slider("alpha", "保留原透明度 (%)", 40, 0, 100),
    zones = o.choice("zones", "区域", 1, "冻结和死亡|仅冻结|仅死亡|全部"),
    sample = o.choice("sample", "检测范围", 1, "中心和四角|仅中心"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local function affected(t)
    if t==2 then return cfg.zones~=2 end
    return cfg.zones~=3 and (t==9 or t==12 or t==144)
end
local function penalty(x,y,r)
    if cfg.zones==4 then return true end
    local cx,cy=math.floor((x+0.5)/32),math.floor((y+0.5)/32)
    local a=weave.map.region(cx-1,cy-1,3,3,0)
    local b=weave.map.region(cx-1,cy-1,3,3,1)
    local function at(dx,dy)
        local j=5+math.floor((x+dx+0.5)/32)-cx+3*(math.floor((y+dy+0.5)/32)-cy)
        local v=a[j] or 0
        return affected(v%256) or affected(bit32.extract(v,8,8)) or affected((b[j] or 0)%256)
    end
    return at(0,0) or cfg.sample==1 and (at(-r,-r) or at(-r,r) or at(r,-r) or at(r,r))
end
weave.on("render.players",function()
    if cfg.alpha==100 then return end
    local p=weave.world.paused()
    if not p[1] then return end
    local r=weave.world.physics()[1]/3
    for i=1,#p,3 do
        if penalty(p[i+1],p[i+2],r) then weave.render.set(p[i],"paused_opacity",cfg.alpha/100) end
    end
end)
