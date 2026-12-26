-- id=tater.finish-name
-- name=Tater 终点临时改名
-- version=1.1.0
-- default=0
-- category=游戏工具
-- description=本体或分身接近终点时，临时切换到玩家自己填写的公开名字。仅支持 0.6。
-- usage=填写新名字并点「应用」，最多 15 字节。默认未设置。服务器可能拒绝或延迟，不能保证成绩归属。
-- parameters=终点搜索半径 (格)、生效角色、复原时机
-- tags=tc_change_name_near_finish
-- permissions=profile.alias
-- required=profile.alias
-- texts=name|新名字

local o = weave.options
local cfg = {
    radius = o.slider("radius", "终点搜索半径 (格)", 10, 1, 32),
    who = o.choice("who", "生效角色", 1, "当前|本体|分身"),
    restore = o.choice("restore", "复原时机", 1, "死亡时|离开地图时"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("profile.alias") then print("等待授权 profile.alias") return end

local defaults = {name = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 15 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)

local changed,last,nextTry = {},nil,0
weave.on("session.reset",function() table.clear(changed) last,nextTry = nil,0 end)
weave.on("game.death",function(id)
    if cfg.restore == 1 and changed[id] and weave.profile.alias(changed[id],"") then changed[id] = nil end
end)
weave.on("tick",function(tick)
    if text.name == "" or last and tick >= last and tick < nextTry then return end
    local c = weave.world.clock()
    if not c[6] or c[7] == 1 then return end
    local conn = if cfg.who == 1 then c[6] else cfg.who-2
    local id = c[4+conn]
    if id < 0 or changed[id] then return end
    local a = weave.world.actor(id)
    if not a[1] then return end
    last,nextTry = tick,tick+5
    local r,n = cfg.radius,2*cfg.radius+1
    local cells = weave.map.region(math.floor(a[2]/32)-r,math.floor(a[3]/32)-r,n,n,0)
    for i,v in ipairs(cells) do
        if bit32.band(v,255) ~= 34 and bit32.extract(v,8,8) ~= 34 then continue end
        if ((i-1)%n-r)^2+(math.floor((i-1)/n)-r)^2 > r*r then continue end
        if weave.profile.alias(conn,text.name) then changed[id] = conn else nextTry = tick+5*c[2] end
        break
    end
end)
