#include <core/mod_page.h>
#include <core/platform.h>
#include <mods/catalog.h>

#include <chrono>
#include <fstream>
#include <iostream>
#include <stdexcept>

namespace
{
namespace fs = std::filesystem;
void Check(bool Ok, int Line)
{
	if(!Ok)
		throw std::runtime_error("platform assertion at line " + std::to_string(Line));
}
#define CHECK(Test) Check((Test), __LINE__)

void Write(const fs::path &Path, std::string_view Data)
{
	fs::create_directories(Path.parent_path());
	std::ofstream Out(Path, std::ios::binary);
	Out << Data;
	CHECK(Out.good());
}

struct CFixture
{
	fs::path m_Root;
	tw::CCatalog m_Catalog;
	std::string m_Log;
	int m_Result = 0;
	tw::CPlatform m_Platform;

	explicit CFixture(const fs::path &Root) :
		m_Root(Root),
		m_Catalog(Root),
		m_Platform(Root)
	{
		m_Platform.SetLogger([this](const char *pText) { m_Log += pText; m_Log += '\n'; });
		m_Platform.Event("update", "number");
		m_Platform.Event("screen", "");
		CHECK(m_Platform.Register("test.add", "number->nil", "", "", [](void *p, const TwCall *pCall) {
			*static_cast<int *>(p) += int(pCall->args[0].number);
			return TwNil();
		}, &m_Result));
		CHECK(m_Platform.Register("test.secret", "->number", "secret.read", "", [](void *, const TwCall *) {
			return TwNumber(123);
		}, nullptr));
	}
	void Script(std::string_view Id, std::string_view Source)
	{
		Write(m_Root / "mods" / (std::string(Id) + ".luau"), Source);
	}
	void Reload()
	{
		m_Platform.Reload();
		m_Platform.Pump();
	}
};

void ManagerPage(const fs::path &Root)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	tw::CModPage Page(P);
	F.Script("alpha", R"(
weave.options.slider("width", "宽度", 50, 5, 100)
weave.options.choice("style", "样式", 2, "圆|方")
weave.on("options.changed", function(key, value) weave.test.add(value) end)
)");
	F.Script("beta", "-- permissions=secret.read\n");
	F.Script("manager", R"(-- permissions=ui.manager
-- replaces=manager
if not weave.allowed("ui.manager") then return end
local m = weave.manager
assert(not pcall(m.field, 1, "name"))
weave.on("manager.replace", function(w, h, x, y, click, held, up, wheel, zh, dt, rows, states, focus)
	assert(#states == 3 and m.field(1, "id") == "alpha" and m.info(1)[2] == 2)
	assert(m.label(1, 2, 1) == "圆" and m.label(1, 1, 0) == "宽度")
	assert(m.option(1, 1)[4] == 50)
	assert(not pcall(m.field, 1, "path") and not pcall(m.field, 2.5, "id"))
	assert(not m.request(2, "toggle", 0, 0) and not m.request(1, "grant", 0, 0))
	assert(not m.request(1, "set", 1, 101) and not m.request(1, "set", 1, 6.5))
	assert(m.request(1, "set", 1, 71) == (up and rows[1] == 1))
	if up and rows[1] == 1 then assert(not m.request(1, "toggle", 0, 0)) end
	if focus == "crash" then error("page fault") end
	return focus ~= "skip"
end)
)");
	P.Start();
	CHECK(!Page.Provider());
	const auto Digest = P.Catalog().Find("manager")->m_Digest;
	CHECK(P.Permission("manager", Digest, "ui.manager", true));
	P.Pump();
	CHECK(Page.Provider() && std::string_view(Page.Provider()) == "manager");
	const double aStates[] = {1, 1, 1};
	const double aRows[] = {1, 2, 3};
	tw::SPageFrame Frame;
	Frame.m_States = aStates;
	Frame.m_Rows = aRows;
	tw::CModPage::SAction Action;
	using EAction = tw::CModPage::EAction;
	CHECK(Page.Render(Frame, Action) && Action.m_Type == EAction::NONE);
	Frame.m_Released = true;
	Frame.m_Rows = Frame.m_Rows.subspan(1);
	CHECK(Page.Render(Frame, Action) && Action.m_Type == EAction::NONE);
	Frame.m_Rows = aRows;
	CHECK(Page.Render(Frame, Action) && Action.m_Type == EAction::SET);
	CHECK(Action.m_Id == "alpha" && Action.m_Key == "width" && Action.m_Value == 71 && F.m_Result == 0);
	CHECK(P.SetOption(Action.m_Id, Action.m_Key, Action.m_Value) && F.m_Result == 71);
	Frame.m_pFocus = "skip";
	CHECK(!Page.Render(Frame, Action) && Action.m_Type == EAction::NONE);
	CHECK(P.Permission("manager", Digest, "ui.manager", false));
	P.Pump();
	CHECK(!Page.Provider() && !Page.Render(Frame, Action));
	CHECK(P.Permission("manager", Digest, "ui.manager", true));
	P.Pump();
	Frame.m_pFocus = "crash";
	CHECK(!Page.Render(Frame, Action) && Action.m_Type == EAction::NONE);
	CHECK(!Page.Provider() && P.Active("alpha") && F.m_Result == 71);
}

void PlayerOptions(const fs::path &Root)
{
	CFixture F(Root);
	const std::string Source = R"(
local amount = weave.options.slider("amount", "粒子数量", 50, 1, 100)
local style = weave.options.choice("style", "样式", 1, "点|线|星")
weave.on("options.changed", function(key, value)
	assert(weave.options.get(key) == value)
	if key == "amount" then amount = value else style = value end
	weave.test.add(value)
end)
weave.on("screen", function() weave.test.add(amount * style) end)
)";
	F.Script("trail", Source);
	F.Script("other", Source);
	F.Script("duplicate", Source + R"(weave.options.slider("amount", "重复", 10, 0, 100))");
	F.Script("invalid", R"(weave.options.choice("shape","形状",2,"圆||方"))");
	F.Script("range", R"(weave.options.slider("x","位置",1.5,1,10))");
	F.Script("late", R"(weave.on("update", function() weave.options.slider("x","位置",5,1,10) end))");
	F.m_Platform.Start();
	auto &P = F.m_Platform;
	CHECK(P.Active("trail") && P.Active("other") && P.Options("trail").size() == 2);
	CHECK(!P.Active("duplicate") && !P.Active("invalid") && !P.Active("range"));
	P.Emit("update", {TwNumber(0)});
	CHECK(!P.Active("late") && P.Options("late").empty());
	CHECK(!P.SetOption("unknown", "amount", 60) && !P.SetOption("trail", "bad", 60));
	CHECK(!P.SetOption("trail", "amount", 101) && !P.SetOption("trail", "style", 0));
	CHECK(P.SetOption("trail", "style", 2) && P.SetOption("trail", "amount", 80));
	CHECK(P.SetOption("trail", "amount", 80) && F.m_Result == 82);
	CHECK(P.Options("other")[0].m_Value == 50);
	F.Reload();
	F.m_Result = 0;
	P.Emit("screen");
	CHECK(F.m_Result == 160 + 50);
	CHECK(P.ResetOptions("trail") && F.m_Result == 210 + 50 + 1);
	F.Reload();
	CHECK(P.Options("trail")[0].m_Value == 50 && P.Options("trail")[1].m_Value == 1);
	CHECK(P.SetOption("trail", "amount", 90));
	F.Script("trail", Source + "-- 更新后的文件");
	F.Reload();
	CHECK(P.Options("trail")[0].m_Value == 50);
	P.Command("disable", "trail");
	P.Pump();
	CHECK(P.Options("trail").empty() && !P.SetOption("trail", "style", 1));
}

void OptionsStorageAndFailures(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("unsafe", R"(
weave.options.choice("style", "主题", 2, "甲|乙")
weave.options.slider("x", "位置", 4, -10, 10)
)");
	F.Script("quota", R"(
weave.options.slider("size", "尺寸", 5, 1, 10)
weave.on("options.changed", function() weave.test.add(1) end)
)");
	F.Script("badcallback", R"(
weave.options.slider("size", "尺寸", 5, 1, 10)
weave.on("options.changed", function() error("test callback failure") end)
)");
	F.Script("many", R"(
for i=1,32 do weave.options.slider("size_" .. i, "尺寸", i, 1, 32) end
)");
	F.Script("too_many", R"(
for i=1,33 do weave.options.slider("size_" .. i, "尺寸", i, 1, 33) end
)");
	CHECK(F.m_Catalog.Refresh());
	// 非法选择项必须回退到默认值。合法的负数滑块仍然生效。
	CHECK(F.m_Catalog.Write("unsafe", "tw.options", "style=0\nx=-5\n"));
	// 无剩余键时，不能把写失败的值显示为已保存，也不能通知脚本。
	for(int i = 0; i < 128; ++i)
		CHECK(F.m_Catalog.Write("quota", "taken_" + std::to_string(i), "x"));
	auto &P = F.m_Platform;
	P.Start();
	CHECK(P.Options("unsafe").size() == 2 && P.Options("unsafe")[0].m_Value == 2 && P.Options("unsafe")[1].m_Value == -5);
	CHECK(P.Options("many").size() == 32 && P.Options("too_many").empty() && !P.Active("too_many"));
	CHECK(!P.SetOption("quota", "size", 7));
	CHECK(P.Options("quota").size() == 1 && P.Options("quota")[0].m_Value == 5 && F.m_Result == 0);
	CHECK(P.Active("badcallback") && !P.SetOption("badcallback", "size", 7));
	CHECK(!P.Active("badcallback") && P.Options("badcallback").empty());
	P.Pump();
	CHECK(P.Active("many") && P.Active("quota"));
	CHECK(P.SetOption("many", "size_32", 1));
	CHECK(P.ResetOptions("many") && P.Options("many")[31].m_Value == 32);
}

void IsolationAndReload(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("broken", R"(weave.on("update", function() weave.test.add(1000) end)
error("broken load"))");
	F.Script("consumer", "-- requires=broken\nweave.test.add(2000)");
	F.Script("fails", R"(weave.on("update", function() error("broken update") end))");
	F.Script("working", R"(assert(weave.storage.read("token") == nil)
assert(weave.storage.write("token","private"))
weave.on("update", function(n) weave.test.add(n) end))");
	F.Script("other", R"(assert(weave.storage.read("token") == nil)
assert(not weave.allowed("secret.read"))
assert(not pcall(weave.test.secret))
assert(not pcall(weave.emit, "update", 0))
assert(not pcall(weave.provide, "test.rogue", "->nil", function() end)))");
	F.m_Platform.Start();
	CHECK(!F.m_Platform.Active("broken") && !F.m_Platform.Active("consumer"));
	CHECK(F.m_Platform.Error("broken").find("broken.luau:2") != std::string_view::npos);
	CHECK(F.m_Platform.Active("working") && F.m_Platform.Active("other"));
	CHECK(F.m_Platform.Active("fails"));
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(!F.m_Platform.Active("fails") && F.m_Result == 2);
	CHECK(F.m_Platform.Error("fails").find("fails.luau:1") != std::string_view::npos);
	F.Script("working", R"(weave.on("update", function(n) weave.test.add(n * 3) end))");
	F.m_Platform.Reload();
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 4);
	F.m_Platform.Pump();
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 10);
	F.m_Platform.Command("disable", "working");
	F.m_Platform.Pump();
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 10);
	F.m_Platform.Shutdown();
	F.m_Platform.Shutdown();
	CHECK(!F.m_Platform.Listening("update"));
}

void ServicesAndGrants(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("mathlib", R"(-- permissions=secret.read
weave.provide("mathlib.twice", "number->number", function(n) return n * 2 end)
weave.provide("mathlib.proxy", "->number", function()
    local ok, result = pcall(weave.test.secret)
    return if ok then result else -1
end))");
	F.Script("dependent", R"(-- requires=mathlib
assert(weave.mathlib.proxy() == -1)
weave.on("update", function(n) weave.test.add(weave.mathlib.twice(n)) end))");
	F.Script("undeclared", R"(assert(not pcall(weave.call, "mathlib.twice", 2)))");
	F.Script("authorized", R"(-- permissions=secret.read
assert(weave.test.secret() == 123))");
	CHECK(F.m_Catalog.Refresh());
	CHECK(F.m_Catalog.Grant("mathlib", "secret.read", true));
	CHECK(F.m_Catalog.Grant("authorized", "secret.read", true));
	F.m_Platform.Start();
	CHECK(F.m_Platform.Active("authorized") && F.m_Platform.Active("undeclared") && F.m_Platform.Active("dependent"));
	F.m_Platform.Emit("update", {TwNumber(5)});
	CHECK(F.m_Result == 10);
	F.Script("authorized", "-- permissions=secret.read\nassert(not pcall(weave.test.secret))");
	F.Reload();
	CHECK(F.m_Platform.Active("authorized"));
}

void TogglePreservesState(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("provider", R"(weave.provide("provider.get", "->number", function() return 10 end))");
	F.Script("reader", R"(-- requires=provider
weave.on("update", function() weave.test.add(weave.provider.get()) end))");
	F.Script("separate", R"(local n = 0
weave.on("update", function()
	n += 1
	weave.test.add(n)
end))");
	F.m_Platform.Start();
	F.m_Platform.Emit("update", {TwNumber(0)});
	CHECK(F.m_Result == 11);
	F.m_Platform.Command("disable", "provider");
	CHECK(F.m_Platform.Active("reader"));
	F.m_Platform.Pump();
	CHECK(!F.m_Platform.Active("reader") && !F.m_Platform.Active("provider"));
	F.m_Platform.Emit("update", {TwNumber(0)});
	CHECK(F.m_Result == 13);
	F.m_Platform.Command("enable", "provider");
	F.m_Platform.Pump();
	F.m_Platform.Emit("update", {TwNumber(0)});
	CHECK(F.m_Result == 26);
	F.Script("provider", R"(weave.provide("provider.get", "->number", function() return 100 end))");
	F.m_Platform.Command("enable", "reader");
	F.m_Platform.Pump();
	F.m_Platform.Emit("update", {TwNumber(0)});
	CHECK(F.m_Result == 130);
}

void DiscoverChanges(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("counter", R"(local n = 0
weave.on("screen", function() n += 1 weave.test.add(n) end))");
	F.m_Platform.Start();
	F.m_Platform.Emit("screen");
	CHECK(F.m_Result == 1);
	F.Script("fresh", "weave.test.add(10)");
	F.m_Platform.Command("scan");
	CHECK(!F.m_Platform.Active("fresh"));
	F.m_Platform.Pump();
	F.m_Platform.Emit("screen");
	CHECK(F.m_Result == 13 && F.m_Platform.Active("fresh"));
	F.Script("fresh", "weave.test.add(100)");
	F.m_Platform.Command("scan");
	F.m_Platform.Pump();
	F.m_Platform.Emit("screen");
	CHECK(F.m_Result == 116);
	CHECK(fs::remove(Root / "mods/fresh.luau"));
	F.m_Platform.Command("scan");
	F.m_Platform.Pump();
	F.m_Platform.Emit("screen");
	CHECK(F.m_Result == 120 && !F.m_Platform.Active("fresh"));
}

void SelectedPanel(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("one", R"(weave.on("screen", function() weave.test.add(1) end))");
	F.Script("two", R"(weave.on("screen", function() weave.test.add(10) end))");
	F.m_Platform.Start();
	CHECK(F.m_Platform.Listening("screen", "one") && !F.m_Platform.Listening("screen", "missing"));
	F.m_Platform.EmitTo("two", "screen");
	F.m_Platform.EmitTo("", "screen");
	CHECK(F.m_Result == 10);
	F.m_Platform.Command("disable", "two");
	F.m_Platform.Pump();
	F.m_Platform.EmitTo("two", "screen");
	CHECK(!F.m_Platform.Listening("screen", "two") && F.m_Result == 10);
	F.m_Platform.EmitTo("one", "screen");
	CHECK(F.m_Result == 11);
}

void CallbackFailure(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("provider", R"(weave.test.add(1)
weave.on("update", function() error("bad update") end))");
	F.Script("listener", R"(-- requires=provider
weave.on("update", function() weave.test.add(100) end))");
	F.Script("consumer", R"(-- requires=listener
weave.on("update", function() weave.test.add(1000) end))");
	F.Script("unrelated", R"(weave.on("update", function() weave.test.add(10) end))");
	F.m_Platform.Start();
	CHECK(F.m_Result == 1 && F.m_Platform.Active("consumer"));
	F.m_Platform.Emit("update", {TwNumber(1)});
	CHECK(F.m_Result == 11 && !F.m_Platform.Active("provider"));
	CHECK(!F.m_Platform.Active("consumer") && !F.m_Platform.Active("listener"));
	F.m_Platform.Pump();
	CHECK(!F.m_Platform.Error("provider").empty() && !F.m_Platform.Error("consumer").empty());
	F.m_Platform.Command("disable", "unrelated");
	F.m_Platform.Pump();
	CHECK(F.m_Result == 11 && !F.m_Platform.Active("provider") && !F.m_Platform.Listening("update"));
	F.m_Platform.Command("enable", "unrelated");
	F.m_Platform.Pump();
	CHECK(F.m_Result == 11 && !F.m_Platform.Active("provider") && F.m_Platform.Active("unrelated"));
	F.m_Platform.Command("disable", "provider");
	F.m_Platform.Pump();
	F.m_Platform.Command("enable", "provider");
	F.m_Platform.Pump();
	CHECK(F.m_Result == 12 && F.m_Platform.Active("consumer"));
	F.m_Platform.Emit("update", {TwNumber(1)});
	CHECK(F.m_Result == 22);
	F.Script("provider", "weave.test.add(2)");
	F.Reload();
	CHECK(F.m_Platform.Error("provider").empty() && F.m_Platform.Active("consumer"));
	F.m_Platform.Emit("update", {TwNumber(1)});
	CHECK(F.m_Result == 1134);
}

void PermissionReview(const fs::path &Root)
{
	CFixture F(Root);
	const auto Script = R"(-- permissions=secret.read
weave.on("update", function()
	if weave.allowed("secret.read") then weave.test.add(weave.test.secret()) end
end))";
	F.Script("requester", Script);
	F.m_Platform.Start();
	const auto Digest = F.m_Platform.Catalog().Find("requester")->m_Digest;
	CHECK(!F.m_Platform.Permission("requester", Digest, "secret.extra", true));
	CHECK(F.m_Platform.Permission("requester", Digest, "secret.read", true));
	F.m_Platform.Emit("update", {TwNumber(1)});
	CHECK(F.m_Result == 0);
	F.m_Platform.Pump();
	F.m_Platform.Emit("update", {TwNumber(1)});
	CHECK(F.m_Result == 123);
	CHECK(F.m_Platform.Permission("requester", Digest, "secret.read", false));
	F.m_Platform.Pump();
	F.m_Platform.Emit("update", {TwNumber(1)});
	CHECK(F.m_Result == 123);
	F.Script("requester", std::string(Script) + "\n-- changed");
	CHECK(!F.m_Platform.Permission("requester", Digest, "secret.read", true));
	F.Reload();
	CHECK(F.m_Platform.Active("requester") && !F.m_Platform.Catalog().Find("requester")->Allows("secret.read"));
}

void Slots(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("a", "-- replaces=hud\nweave.on('screen', function() weave.test.add(1) return true end)");
	F.Script("b", "-- replaces=hud\nweave.on('screen', function() weave.test.add(2) return true end)");
	F.m_Platform.Start();
	CHECK(!F.m_Platform.Selected("hud") && !F.m_Platform.Replace("hud", "screen"));
	CHECK(F.m_Catalog.Refresh() && F.m_Catalog.Select("hud", "b"));
	F.Reload();
	CHECK(F.m_Platform.Selected("hud", "screen") && F.m_Platform.Replace("hud", "screen"));
	CHECK(F.m_Result == 2);
	F.Script("b", "-- replaces=hud\nweave.on('screen', function() error('failure') end)");
	F.Reload();
	CHECK(!F.m_Platform.Replace("hud", "screen") && !F.m_Platform.Selected("hud"));
	CHECK(F.m_Platform.Active("a"));
}

void ForeignRuntime(const fs::path &Root, const fs::path &Library, const fs::path &Future)
{
	CFixture F(Root);
	const auto Runtime = Root / "mods" / "runtime";
	const auto User = Root / "mods" / "script";
	Write(Runtime / "manifest.ini", "id=test.runtime\nlibrary=language.dll\n");
	Write(User / "manifest.ini", "id=sample\nruntime=test.runtime\nrequires=test.runtime\nscript=program.txt\n");
	Write(User / "program.txt", "42");
	F.Script("regular", "weave.on('update', function() weave.test.add(1) end)");
	fs::copy_file(Library, Runtime / "language.dll");
	F.m_Platform.Start();
	CHECK(!F.m_Platform.Active("sample") && F.m_Platform.Active("regular"));
	CHECK(F.m_Catalog.Refresh());
	CHECK(F.m_Catalog.Trust("test.runtime", F.m_Catalog.Find("test.runtime")->m_Digest));
	F.Reload();
	CHECK(F.m_Platform.Active("test.runtime") && !F.m_Platform.Active("sample"));
	CHECK(F.m_Catalog.Grant("sample", "runtime.test.runtime", true));
	F.Reload();
	CHECK(F.m_Platform.Active("sample"));
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 45);
	F.m_Log.clear();
	F.m_Platform.Command("disable", "test.runtime");
	F.m_Platform.Pump();
	CHECK(!F.m_Platform.Active("sample") && F.m_Platform.Active("regular"));
	CHECK(F.m_Log.find("program stopped") < F.m_Log.find("runtime stopped"));
	CHECK(F.m_Log.find("runtime stopped") != std::string::npos);
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 46);
	fs::copy_file(Future, Runtime / "language.dll", fs::copy_options::overwrite_existing);
	CHECK(F.m_Catalog.Refresh());
	CHECK(F.m_Catalog.Trust("test.runtime", F.m_Catalog.Find("test.runtime")->m_Digest));
	F.m_Platform.Command("enable", "test.runtime");
	F.m_Platform.Pump();
	CHECK(!F.m_Platform.Active("test.runtime") && !F.m_Platform.Active("sample"));
	CHECK(F.m_Platform.Error("test.runtime").starts_with("incompatible ABI"));
}

void NativeMod(const fs::path &Root, const fs::path &Library)
{
	CFixture F(Root);
	const auto Package = Root / "mods" / "provider";
	Write(Package / "manifest.ini", "id=counter\nlibrary=plugin.dll\n");
	fs::copy_file(Library, Package / "plugin.dll");
	F.Script("user", R"(-- requires=counter
local old = weave.counter.open(0)
assert(weave.counter.close(old))
local current = weave.counter.open(40)
assert(not pcall(weave.counter.add, old, 1))
assert(not pcall(weave.counter.add, 1, 100))
assert(not pcall(weave.counter.add, buffer.create(32), 100))
weave.on("counter.changed", function(value) weave.test.add(value) end)
weave.on("update", function(n) assert(weave.counter.add(current, n) == 42) end))");
	F.m_Platform.Start();
	CHECK(!F.m_Platform.Active("counter") && !F.m_Platform.Active("user"));
	CHECK(F.m_Catalog.Refresh());
	const auto *pMod = F.m_Catalog.Find("counter");
	CHECK(pMod && F.m_Catalog.Trust("counter", pMod->m_Digest));
	F.Reload();
	if(!F.m_Platform.Active("user"))
		std::cerr << F.m_Log;
	CHECK(F.m_Platform.Active("counter") && F.m_Platform.Active("user"));
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 42 && F.m_Platform.Active("user"));
	F.m_Platform.Command("api");
	CHECK(fs::file_size(Root / "api.md") > 0 && fs::file_size(Root / "weave.d.luau") > 0);
	F.Reload();
	F.m_Platform.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 84);
	Write(Package / "manifest.ini", "id=counter\nlibrary=plugin.dll\nbuild=incompatible\n");
	F.Reload();
	CHECK(!F.m_Platform.Active("counter") && !F.m_Platform.Active("user"));
}
}

int main(int argc, char **argv)
{
	try
	{
		CHECK(argc == 4);
		const auto Root = fs::current_path() / "tmp" / "tests" /
			("platform-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
		CHECK(fs::create_directories(Root));
		ManagerPage(Root / "manager");
		PlayerOptions(Root / "options");
		OptionsStorageAndFailures(Root / "options_storage");
		IsolationAndReload(Root / "isolation");
		ServicesAndGrants(Root / "services");
		TogglePreservesState(Root / "toggle");
		DiscoverChanges(Root / "scan");
		SelectedPanel(Root / "panel");
		CallbackFailure(Root / "failure");
		PermissionReview(Root / "review");
		Slots(Root / "slots");
		NativeMod(Root / "native", argv[1]);
		ForeignRuntime(Root / "runtime", argv[2], argv[3]);
		std::cout << "TeeWeave integration tests passed\n";
		return 0;
	}
	catch(const std::exception &e)
	{
		std::cerr << e.what() << '\n';
		return 1;
	}
}
