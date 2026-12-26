-- id=test.mesh
-- 四角使用不同颜色。测试读取实际画面，不依赖图形后端的颜色槽位或顶点布局。
local done=false
local function checkMap()
    local m=weave.map
    assert(#m.fingerprint()==64 and string.match(m.fingerprint(),"^%x+$"))
    assert(m.layer_name(-1)=="" and m.image_name(-1)=="")
    assert(#m.world_quads(-1,0,0,1)==0)
    local info=m.info()
    local layers,quads,flat=0,0,0
    for gid=0,info[3]-1 do
        local group=m.group(gid)
        for l=group[1],group[1]+group[2]-1 do
            local data=m.layer(l)
            if data[1]~=3 or data[3]==0 then continue end
            layers+=1
            assert(type(m.layer_name(l))=="string" and type(m.image_name(data[6]))=="string")
            assert(#m.world_quads(gid,l,data[3],1)==0)
            assert(#m.world_quads(gid,l,0,513)==0)
            local batch=m.world_quads(gid,l,0,512)
            assert(#batch==math.min(512,data[3])*14)
            quads+=#batch/14
            for i=1,#batch,14 do
                local pos=m.quad(l,(i-1)/14)
                assert(batch[i+12]==pos[35] and batch[i+13]==pos[37])
                if group[3]==0 and group[4]==0 and group[5]==100 and group[6]==100 and pos[35]<0 then
                    for j,v in ipairs({1,3,7,5}) do
                        assert(math.abs(batch[i+(j-1)*3]-pos[v])<0.05)
                        assert(math.abs(batch[i+(j-1)*3+1]-pos[v+1])<0.05)
                    end
                    flat+=1
                end
            end
        end
    end
    assert(layers>0 and quads>0)
    print("TW_MAP_QUADS",layers,quads,flat)
end
weave.on("world.after_names",function()
    local id=weave.game.local_id()
    if id<0 then return end
    if not done then
        checkMap()
        assert(not weave.draw.skin_mesh(id,0,1,{1,2,3}))
        assert(not weave.draw.skin_mesh(-1,0,1,table.create(16,0)))
        assert(not weave.draw.skin_mesh(id,4,1,table.create(16,0)))
        assert(not weave.draw.skin_mesh(id,0,1.1,table.create(16,0)))
        assert(not weave.draw.skin_mesh(id,1,1,table.create(4112,0)))
        local bad = table.create(16,0)
        bad[11]=1.01
        assert(not weave.draw.skin_mesh(id,1,1,bad))
        assert(not pcall(weave.draw.mesh, {1,2,3}))
        assert(not pcall(weave.draw.mesh, {1,2,-1,3,4,0,5,6,0,7,8,0}))
        assert(not pcall(weave.draw.mesh, table.create(6156,0)))
        done=true
        print("TW_MESH")
    end
    local r=weave.world.bounds()
    local w,h=r[3]-r[1],r[4]-r[2]
    -- 同一皮肤分别用完整四边形和两片三角形绘制，底色固定以便比较贴图接缝。
    local size=h/5
    local ay,by=r[2]+0.1*h,r[2]+0.3*h
    for j=1,2 do
        local ax=r[1]+(if j==1 then 0.5 else 0.75)*w
        local bx=ax+size
        weave.draw.rect(ax,ay,size,size,0x102030FF,0)
        local row = if j==1 then {ax,ay,0,0, bx,ay,1,0, bx,by,1,1, ax,by,0,1}
            else {ax,ay,0,0, bx,ay,1,0, bx,by,1,1, bx,by,1,1,
                ax,ay,0,0, bx,by,1,1, ax,by,0,1, ax,by,0,1}
        assert(weave.draw.skin_mesh(id,2,1,row))
        assert(weave.draw.skin_mesh(id,0,1,row))
    end
    local x,y=r[1]+0.2*w,r[2]+0.3*h
    local u,v=r[1]+0.4*w,r[2]+0.5*h
    weave.draw.mesh({x,y,0xFF0000FF, u,y,0x00FF00FF, u,v,0x0000FFFF, x,v,0xFFFFFFFF})
end)
