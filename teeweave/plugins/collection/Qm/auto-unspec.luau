-- id=qm.auto-unspec
-- name=Qm 锤醒退出观战
-- version=1.0.0
-- default=0
-- permissions=game.spectate

-- 受控角色被其他玩家锤醒后请求退出观战。可改为任一角色被锤醒后让两者都退出。
-- 操作 需要服务器提供可见的暂停角色和扩展快照。退出请求使用 /spec。
local o = weave.options
local cfg = {
    both = o.choice("both", "联动范围", 1, "仅当前|联动两个角色"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.spectate") then print("等待授权 game.spectate") return end

-- 锤击事件不提供攻击者。只接受附近唯一一个近期挥锤的角色，歧义时跳过。
local function hitter(id, s, tick, events, actors)
    if s[1] ~= 1 then return nil end
    local near = false
    for i = 1,#events,4 do
        if events[i] == 1 and (events[i+1]-s[5])^2 + (events[i+2]-s[6])^2 <= 34^2 then
            near = true
            break
        end
    end
    if not near then return nil end
    local candidate
    for i = 1,#actors,18 do
        local other = actors[i]
        local age = tick - actors[i+8]
        if other ~= id and actors[i+7] == 0 and age >= 0 and age <= 4 then
            local p = weave.world.status(other)
            if p[1] == 1 and (p[5]-s[5])^2 + (p[6]-s[6])^2 <= 74^2 then
                if candidate then return nil end
                candidate = other
            end
        end
    end
    return candidate
end
local function awoke(id, s, c)
    if s[1] ~= 1 or s[8] ~= 0 or s[10] ~= 0 then return false end
    if s[7] ~= -1 and s[7] <= c[1] then return false end
    local by = hitter(id, s, c[1], weave.world.objects(4), weave.world.actors())
    return by and by ~= c[4] and by ~= c[5]
end
weave.on("tick",function(_,swapped)
    local c = weave.world.clock()
    if swapped or not c[6] or c[7] == 1 then return end
    local a,b = c[4],c[5]
    local sa,sb = weave.world.status(a),weave.world.status(b)
    local function leave(conn,s)
        if s[2] == 1 or s[3] == 1 then weave.game.unspec(conn) end
    end
    if cfg.both == 2 then
        if awoke(a,sa,c) or awoke(b,sb,c) then leave(0,sa) leave(1,sb) end
    else
        local s = if c[6] == 0 then sa else sb
        if awoke(c[4+c[6]], s, c) then leave(c[6],s) end
    end
end)
