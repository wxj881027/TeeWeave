-- id=arghena.mirror
-- name=Arghena 角色贴图转向
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 根据瞄准方向翻转本体、分身或其他角色的身体，保留脚、眼神和武器原有方向。
-- 操作 只影响主世界里的身体贴图。选择移动方向时，停下后保留最后朝向。
local o = weave.options
local cfg = {
    main = o.choice("main", "本体", 1, "开|关"),
    dummy = o.choice("dummy", "分身", 1, "开|关"),
    others = o.choice("others", "其他角色", 2, "开|关"),
    source = o.choice("source", "方向来源", 1, "瞄准|移动"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local last={}
weave.on("session.reset",function() table.clear(last) end)
weave.on("game.death",function(id) last[id]=nil end)
weave.on("render.players",function()
    local clock,a=weave.world.clock(),weave.world.actors()
    local me=weave.game.local_id()
    for i=1,#a,18 do
        local id=a[i]
        local enabled=if id==clock[4] then cfg.main elseif id==clock[5] then cfg.dummy else cfg.others
        if enabled==2 then last[id]=nil continue end
        local x=math.cos(a[i+5])
        if cfg.source==2 then
            x=a[i+6]
        elseif id==me then
            local s=weave.game.controls()
            if s[5] then x=s[5] end
        end
        if math.abs(x)>0.001 then last[id]=x<0 end
        if last[id] then weave.render.set(id,"flip_body",1) end
    end
end)
