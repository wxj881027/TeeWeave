-- 事件、模拟时间和快照由用例主动推进。只替代宿主 I/O，加载安装包本身的实现。
function scenario(name, params, denied)
    local events, options, calls = {}, {}, {}
    local f = {
        clock = {100, 50, 0, 5, -1, 0, 0}, race = {-1, 0, 0, 0, 50},
        mode = "DDRace", actors = {}, weapons = {}, names = {}, tiles = {},
        options = options, events = events, calls = calls, actions = {},
    }
    function f.add(id, x, y)
        local a = {id, x or 64, y or 64, 0, 0, 0, 0, 1, 0, 0, -1, 64, 64, -1, 0, 0, 0, 0}
        f.actors[id] = a
        return a
    end
    f.me = f.add(5)
    local function declare(key, _, value)
        assert(options[key] == nil and #key<=48 and string.match(key,"^[a-z0-9_%-]+$"), key)
        options[key] = (params or {})[key] or value
        return options[key]
    end
    function f.emit(event, ...)
        if events[event] then
            local result
            for _,cb in ipairs(events[event]) do
                local ok,ret = pcall(cb, ...)
                if not ok then error(name.." "..event.." "..tostring(ret)) end
                result = ret
            end
            return result
        end
    end
    function f.tick(t, swapped)
        f.clock[1] = t
        f.emit("tick", t, swapped or false)
    end
    function f.change(key, value)
        assert(options[key])
        options[key] = value
        f.emit("options.changed", key, value)
    end
    function f.input(key)
        local s = key or {}
        table.clear(calls)
        local l, r = s.left or 0, s.right or 0
        f.emit("control.sample", {f.clock[6], l, r, r - l, s.jump or 0, s.hook or 0, s.fire or 0,
            s.x or 100, s.y or 0, s.weapon or 0, s.ms or f.clock[1] * 20, f.clock[1] + 1})
        return calls
    end
    function f.record(op)
        return function(...)
            calls[op] = {...}
            table.insert(f.actions, {op, ...})
            return true
        end
    end
    local function localId() return f.clock[4 + f.clock[6]] end
    f.services, f.publicEvents, f.messages = {}, {}, {}
    local w = {
        provide = function(id, signature, fn)
            assert(not f.services[id])
            f.services[id] = {signature = signature, call = fn}
        end,
        event = function(id, signature)
            assert(not f.publicEvents[id])
            f.publicEvents[id] = signature
        end,
        emit = function(id, ...)
            assert(f.publicEvents[id])
            table.insert(f.messages, {id, ...})
            f.emit(id, ...)
        end,
        on = function(event, cb)
            if not events[event] then events[event] = {} end
            table.insert(events[event],cb)
        end,
        allowed = function(perm) return not (denied or {})[perm] end,
        options = {choice = declare, slider = declare},
        game = {
            local_id = localId, connection = function() return f.clock[6] end,
            race = function() return f.race end, mode = function() return f.mode end,
            name = function(id) return f.names[id] or "" end,
            snapshot = function(conn) return (f.snaps or {})[conn] or {} end,
        },
        world = {
            clock = function() return f.clock end,
            weapons = function(id) return f.weapons[id] or -1 end,
            actor = function(id) return f.actors[id] or {} end,
            actors = function()
                local a = {}
                for id = 0, 63 do
                    local row = f.actors[id]
                    if row then table.move(row, 1, #row, #a + 1, a) end
                end
                return a
            end,
        },
        map = {tile = function(x,y) return f.tiles[math.floor(x / 32)] or {0, 0, 0, 0} end},
        control = {},
    }
    for _, k in ipairs({"weapon", "aim", "jump", "move", "hook", "cancel_kill", "swap", "hammer", "partner", "fire"}) do
        w.control[k] = f.record(k)
    end
    f.groups, f.contacts, f.storage = {}, {}, {}
    w.follow = {watch = f.record("watch"), stop = f.record("stop"), connect = f.record("connect")}
    w.game.contacts = function() return f.contacts end
    w.world.teams = function() return f.groups end
    w.world.team_limit = function() return f.limit or 64 end
    w.team = {lock=f.record("lock"), join=f.record("join")}
    w.vote = {cast=f.record("cast")}
    w.chat = {drafts=f.record("drafts"),dismiss=f.record("dismiss"),archive=f.record("archive"),send=f.record("send"), direct=f.record("direct"), reply=f.record("reply"), hide=f.record("hide"), mask=f.record("mask")}
    w.storage = {
        read = function(k) return f.storage[k] end,
        write = function(k, value) f.storage[k] = value return true end,
    }
    f.status, f.objects = {}, {}
    w.world.status = function(id)
        if f.status[id] then return f.status[id] end
        local a = f.actors[id]
        if not a then return {} end
        return {1,0,0,0,a[2],a[3],-2,a[16],0,0,-1,-1}
    end
    w.world.paused = function() return f.paused or {} end
    w.world.objects = function(kind) return f.objects[kind] or {} end
    w.world.bounds = function() return f.bounds or {0,0,1280,720} end
    w.render = {local_skin=f.record("local_skin"),set=f.record("set"),outline=f.record("outline"),gradient=f.record("gradient")}
    w.world.expression = function(id) return f.actors[id] and (f.expression or 0) or -1 end
    for _, op in ipairs({"emote","kill","unspec","rescue","connect_dummy"}) do w.game[op] = f.record(op) end
    w.game.practice_move = f.record("practice_move_server")
    w.game.local_hour = function() return f.hour or 12 end
    w.world.switch = function(id) return (f.switches or {})[id] or {} end
    w.game.map_name = function() return f.map or "Training" end
    w.game.players = function()
        local ids = {}
        for i in pairs(f.actors) do table.insert(ids,i) end
        table.sort(ids)
        return ids
    end
    w.game.player = function(id)
        local a = f.actors[id]
        if not a then return {} end
        return {a[2],a[3],a[4],a[5],0,0,30,1,a[16],a[18],a[2],a[3],1}
    end
    w.control.sensitivity=f.record("sensitivity")
    w.control.limit=f.record("limit")
    w.game.hook_line=function(conn) return (f.hookLine or {})[conn] or false end
    w.render.preferred_skin=function(conn) return (f.previewSkin or {})[conn] or false end
    w.game.cursor_world=function() return f.pointer or {160,96} end
    w.map.fingerprint=function() return f.mapId or string.rep("a",64) end
    w.game.aim_world=function() return f.pointer or {160,96} end
    w.world.motion=function(zone) return f.motion or {0.5,10,2,0.5,5,1.5,0.95,550,2000,1.4} end
    w.game.controls = function() return f.controls or {0,0,0,0,120,0} end
    w.camera = {aspect=f.record("aspect"),center=f.record("center"),pan=f.record("pan"),zoom=f.record("zoom"),roll=f.record("roll")}
    w.profile = {alias=f.record("alias")}
    w.chat.whisper_from = f.record("whisper")
    w.sound = {mute=f.record("mute"), gain=f.record("gain")}
    w.render.hide = f.record("hide")
    w.render.range = f.record("range")
    w.game.skin = function(id) return (f.skins or {})[id] or "default" end
    f.zones,f.cache,f.holding = {},{},{}
    w.map.overlay = function() return f.overlay or 0 end
    w.map.group = function(g) return (f.mapGroups or {})[g] or {} end
    w.map.layer = function(i) return (f.mapLayers or {})[i] or {} end
    w.map.layer_name = function(i) return (f.layerNames or {})[i] or "" end
    w.map.image_name = function(i) return (f.images or {})[i] or "" end
    w.map.world_quads = function(g,l,start,num)
        local a=(f.quads or {})[l] or {}
        local dst={}
        assert(num>=1 and num<=512)
        for i=start*14+1,math.min(#a,(start+num)*14) do table.insert(dst,a[i]) end
        return dst
    end
    w.map.info = function() return f.info or {160,96,3,6} end
    w.map.solid = function(x,y)
        local tiles = w.map.tile(x,y)
        return tiles[1]==1 or tiles[1]==3
    end
    w.map.region = function(x,y,width,height,layer)
        assert(width>0 and height>0 and width*height<=8192)
        local out = table.create(width*height,0)
        local cells = f.zones[layer]
        if cells then
            for j=0,height-1 do
                local row = cells[y+j]
                if row then
                    for i=0,width-1 do out[1+j*width+i] = row[x+i] or 0 end
                end
            end
        end
        return out
    end
    w.map.trace = function(x,y,a,b,kind)
        if f.trace then return f.trace(x,y,a,b,kind) end
        local length = math.max(0.01,math.sqrt((a-x)^2+(b-y)^2))
        return {0,a,b,a,b,0,(a-x)/length,(b-y)/length}
    end
    w.map.move_box = function(x,y,vx,vy) return {x+vx,y+vy,vx,vy,0} end
    w.map.speedup = function(x,y)
        if f.boost then return f.boost(x,y) end
        return f.speed or {}
    end
    w.world.colors = function(id) return f.colors or {0xFF6655FF,0xFFAACCFF,1} end
    w.world.held = function(id) return f.holding[id] or {} end
    w.world.physics = function() return f.physics or {28,10,50,0,0,1,1,10,2,0.5,5,1.5,0.95} end
    w.world.tuning = function() return f.tune or {0.5,380,80,1.25,2200,2,7,1000,2,800,1,0,1.25,2750,0.2,13.2,12} end
    w.world.project = function(...) return f.path or {} end
    w.world.checkpoint = function() return f.cp or -1 end
    w.practice = {
        active=function() return f.practicing or false end, player=function(conn) return (f.copies or {})[conn] or {} end,
        items=function() return {} end,
        track=function() return f.track or {} end,
        rescue_target=function() return f.rescueTarget or {} end,
    }
    for _,op in ipairs({"begin","stop","equip","save","restore","swap","move","share_rescue","share_track","rescue"}) do w.practice[op]=f.record("practice_"..op) end
    f.geometry,f.vertices = {},{}
    local function check(row)
        assert(#row%6==0 and #row<=6144,"绘制批次长度错误")
        for i,v in ipairs(row) do
            if i%6==0 then
                assert(v%1==0 and v>=0 and v<=4294967295,"颜色越界 "..tostring(v))
            else
                assert(v==v and math.abs(v)<=16777216,"绘制数值越界")
            end
        end
    end
    local function capture(row)
        check(row)
        table.move(row,1,#row,#f.geometry+1,f.geometry)
    end
    w.draw = {
        skin_mesh = function(id,layer,alpha,row)
            assert(id>=0 and id<64 and layer>=0 and layer<=3 and alpha>=0 and alpha<=1)
            assert(#row>0 and #row%16==0 and #row<=4096)
            for i,v in ipairs(row) do
                if i%4==0 or i%4==3 then assert(v>=0 and v<=1,"贴图坐标越界")
                else assert(v==v and math.abs(v)<=16777216,"皮肤分片坐标越界") end
            end
            f.record("skin_mesh")(id,layer,alpha,table.clone(row))
            return true
        end,
        mesh = function(row)
            assert(#row%12==0 and #row<=6144,"顶点批次数错误")
            for i,v in ipairs(row) do
                if i%3==0 then assert(v%1==0 and v>=0 and v<=4294967295,"顶点颜色越界")
                else assert(v==v and math.abs(v)<=16777216,"顶点坐标越界") end
            end
            table.move(row,1,#row,#f.vertices+1,f.vertices)
        end,
        local_tee = function(...)
            f.record("local_tee")(...)
            return not f.missingSkin
        end,
        sprites = capture, rect=f.record("rect"), icon=f.record("icon"), tee=f.record("tee"),
        cache = function(id,row)
            check(row)
            if f.denyCache then return false end
            f.cache[id] = table.clone(row)
            return true
        end,
        cached = function(id)
            if not f.cache[id] then return false end
            capture(f.cache[id])
            return true
        end,
        release = function(id) f.cache[id]=nil end,
    }
    f.weave = w
    assert(plugins[name], "找不到 " .. name)(w)
    return f
end
