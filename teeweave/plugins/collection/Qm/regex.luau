-- id=qm.regex
-- name=Qm 正则聊天过滤
-- version=1.0.0
-- default=0
-- permissions=chat.filter

-- 按玩家设置的正则表达式筛选公开消息。可以屏蔽命中消息，或只显示命中消息。
-- 操作 F1 输入 tw_text qm.regex pattern ^(广告|推广)[0-9]+$ ，用 - 清空。支持中文、.、^、$、分组、|、*、+、?、字符类、\d、\w、\s 及其大写反集。最多 96 个字符和 12 层括号，不支持反向引用、断言或大括号计数。无效新表达式保留上一条。空表达式不过滤。
local o = weave.options
local cfg = {
    action = o.choice("action", "命中处理", 1, "隐藏命中|只看命中"),
    case = o.choice("case", "大小写", 1, "忽略英文大小写|区分"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.filter") then print("等待授权 chat.filter") return end

-- 编译成 Thompson 非确定有限自动机。同一字符位置的每个状态只访问一次，避免嵌套重复导致指数回溯。
local defaults = {pattern = ""}
local function fold(ch)
    if cfg.case==1 then return string.lower(ch) end
    return ch
end
local function chars(s)
    local out={}
    for _,v in utf8.codes(s) do out[#out+1]=utf8.char(v) end
    return out
end
local classes={
    d=function(s) return s>="0" and s<="9" end,
    w=function(s) return s=="_" or s>="0" and s<="9" or s>="A" and s<="Z" or s>="a" and s<="z" end,
    s=function(s) return s==" " or s=="\t" or s=="\n" or s=="\r" end,
}
local function compile(pattern)
    if pattern=="" then return nil end
    local tokens=chars(pattern)
    assert(#tokens<=96,"超过 96 个字符")
    local pos,count=1,0
    local function pop()
        local s=tokens[pos]
        assert(s,"缺少字符")
        pos+=1
        return s
    end
    local function literal()
        local ch=pop()
        if ch=="\\" then
            local name=pop()
            local fn=classes[string.lower(name)]
            if fn then
                if name==string.lower(name) then return fn end
                return function(s) return not fn(s) end
            end
            assert(not string.find(name,"[%w]"),"不支持的转义或反向引用")
            ch=name
        end
        local v=fold(ch)
        return function(s) return s==v end,v
    end
    local function bracket()
        pop()
        local invert=tokens[pos]=="^"
        if invert then pop() end
        local set={}
        while tokens[pos] and tokens[pos]~="]" do
            local match,left=literal()
            if tokens[pos]=="-" and tokens[pos+1]~="]" then
                pop()
                local _,right=literal()
                assert(left and right and left<=right,"字符范围无效")
                match=function(s) return s>=left and s<=right end
            end
            table.insert(set,match)
        end
        assert(#set>0 and pop()=="]","字符类需要方括号")
        return function(s)
            for _,match in ipairs(set) do if match(s) then return not invert end end
            return invert
        end
    end
    local function state(kind,test)
        count+=1
        return {id=count,kind=kind,test=test}
    end
    local expression
    local function term(depth)
        local head,tip
        while tokens[pos] and tokens[pos]~=")" and tokens[pos]~="|" do
            local ch=tokens[pos]
            local part,tail
            if ch=="(" then
                pop()
                part,tail=expression(depth+1)
                assert(pop()==")","括号未配对")
            else
                if ch=="[" then part=state("match",bracket())
                elseif ch=="." then pop() part=state("match",function() return true end)
                elseif ch=="^" or ch=="$" then part=state(pop())
                else
                    assert(ch~="*" and ch~="+" and ch~="?" and ch~="{" and ch~="}" and ch~="]","意外的重复符或括号")
                    part=state("match",literal())
                end
                tail=state("next")
                part.a=tail
            end
            local repeatOp=tokens[pos]
            if repeatOp=="*" or repeatOp=="?" or repeatOp=="+" then
                pop()
                assert(ch~="^" and ch~="$","不能重复锚点")
                local split,after=state("split"),state("next")
                split.a,split.b=part,after
                if repeatOp=="?" then tail.a=after else tail.a=split end
                if repeatOp~="+" then part=split end
                tail=after
            end
            if tip then tip.a=part else head=part end
            tip=tail
        end
        assert(head,"表达式的一侧为空")
        return head,tip
    end
    expression=function(depth)
        assert(depth<=12,"括号嵌套超过 12 层")
        local start,tail=term(depth)
        while tokens[pos]=="|" do
            pop()
            local alt,last=term(depth)
            local split,after=state("split"),state("next")
            split.a,split.b=start,alt
            tail.a,last.a=after,after
            start,tail=split,after
        end
        return start,tail
    end
    local start,tail=expression(0)
    assert(not tokens[pos],"多余的括号")
    tail.a=state("done")
    return function(line)
        local items=chars(line)
        local current,nextList,stack,seen={},{},{},{}
        for i=1,#items+1 do
            table.insert(current,start)
            local char=items[i] and fold(items[i])
            for _,node in ipairs(current) do
                table.insert(stack,node)
                while #stack>0 do
                    local q=stack[#stack]
                    stack[#stack]=nil
                    if seen[q.id]==i then continue end
                    seen[q.id]=i
                    if q.kind=="done" then return true end
                    if q.kind=="match" then
                        if char and q.test(char) then table.insert(nextList,q.a) end
                    elseif q.kind=="split" then
                        table.insert(stack,q.a)
                        table.insert(stack,q.b)
                    elseif q.kind=="next" or q.kind=="^" and i==1 or q.kind=="$" and not char then
                        table.insert(stack,q.a)
                    end
                end
            end
            table.clear(current)
            current,nextList=nextList,current
        end
        return false
    end
end
local raw=weave.storage.read("pattern") or defaults.pattern
local filter
local function refresh(pattern,save)
    local ok,nextFilter=pcall(compile,pattern)
    if not ok then print("正则未生效",tostring(nextFilter)) return end
    if save and not weave.storage.write("pattern",pattern) then print("保存失败") return end
    raw,filter=pattern,nextFilter
    if save then print("已更新","pattern") end
end
refresh(raw,false)
weave.on("options.text",function(key,value)
    if key~="pattern" then print("参数名为 pattern") return end
    refresh(if value=="-" then "" else value,true)
end)
weave.on("options.changed",function(key)
    if key=="case" then filter=nil refresh(raw,false) end
end)
weave.on("chat.review",function(_,line)
    if not filter then return end
    if filter(line)==(cfg.action==1) then weave.chat.hide() end
end)
