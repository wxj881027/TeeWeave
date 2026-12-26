-- id=gclient.muzzle
-- name=GClient 选择性隐藏枪口闪光
-- version=1.1.0
-- default=0
-- category=画面与声音
-- description=只关闭指定玩家和武器的枪口精灵，保留弹丸、锤击和其他原版特效。
-- usage=先选择作用角色，再逐项选择手枪、霰弹枪和忍者。仅影响本机看到的枪口闪光。
-- parameters=角色范围、手枪、霰弹枪、忍者斩击
-- tags=gc_hide_gun_muzzle_flash
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    gun = o.choice("gun", "手枪", 1, "隐藏|保留"),
    shot = o.choice("shot", "霰弹枪", 1, "隐藏|保留"),
    ninja = o.choice("ninja", "忍者斩击", 2, "隐藏|保留"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local set = weave.render.set
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local row = weave.world.actor(weave.game.local_id())
        if row[1] then fn(row[1],row,1,clock) end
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

local function apply(id,a,i)
    local w=a[i+7]
    if w==1 and cfg.gun==1 or w==2 and cfg.shot==1 or w==5 and cfg.ninja==1 then set(id,"muzzle",0) end
end
weave.on("render.players",function() each(apply) end)
