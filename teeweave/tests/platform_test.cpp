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
	F.Script("beta", "-- permissions=secret.read\n-- description=测试插件\n-- usage=按下动作键\n");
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
	assert(m.field(2, "description") == "测试插件" and m.field(2, "usage") == "按下动作键")
	if focus == "review" then
		assert(m.request(2, "review", 0, 0) == up)
		assert(not m.request(2, "review", 0, 0))
		return true
	end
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
	Frame.m_pFocus = "review";
	CHECK(Page.Render(Frame, Action) && Action.m_Type == EAction::NONE);
	Frame.m_Released = true;
	CHECK(Page.Render(Frame, Action) && Action.m_Type == EAction::REVIEW && Action.m_Id == "beta");
	CHECK(!P.Catalog().Find("beta")->Allows("secret.read"));
	Frame.m_pFocus = "";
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
for i=1,128 do weave.options.slider("size_" .. i, "尺寸", i, 1, 128) end
)");
	F.Script("too_many", R"(
for i=1,129 do weave.options.slider("size_" .. i, "尺寸", i, 1, 129) end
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
	CHECK(P.Options("many").size() == 128 && P.Options("too_many").empty() && !P.Active("too_many"));
	CHECK(!P.SetOption("quota", "size", 7));
	CHECK(P.Options("quota").size() == 1 && P.Options("quota")[0].m_Value == 5 && F.m_Result == 0);
	CHECK(P.Active("badcallback") && !P.SetOption("badcallback", "size", 7));
	CHECK(!P.Active("badcallback") && P.Options("badcallback").empty());
	P.Pump();
	CHECK(P.Active("many") && P.Active("quota"));
	CHECK(P.SetOption("many", "size_128", 1));
	CHECK(P.ResetOptions("many") && P.Options("many")[127].m_Value == 128);
}

void ExplicitMigration(const fs::path &Root)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	const auto Old = R"(-- permissions=secret.read
-- actions=tool.go|执行
weave.options.slider("amount", "数量", 5, 1, 100)
weave.options.choice("style", "样式", 1, "细|粗|双")
weave.options.slider("old", "旧设置", 8, 1, 10)
)";
	F.Script("tool", Old);
	F.Script("other", "-- another owner");
	P.Start();
	const auto Original = P.Catalog().Find("tool")->m_Digest;
	CHECK(P.Permission("tool", Original, "secret.read", true));
	P.Pump();
	CHECK(P.SetOption("tool", "amount", 42) && P.SetOption("tool", "style", 3));
	CHECK(P.WriteBindings("tool", "tool.go 52 0 " + std::string(64, 'a') + "\nremoved.action 22 0\n"));
	CHECK(F.m_Catalog.Refresh() && F.m_Catalog.Write("tool", "secret", "old"));
	CHECK(F.m_Catalog.Write("tool", "kept", "old") && F.m_Catalog.Write("other", "unrelated", "no"));
	F.Script("tool", R"(-- permissions=secret.read
-- actions=tool.go|执行
weave.options.slider("amount", "数量", 10, 1, 50)
weave.options.choice("style", "样式", 1, "细|粗")
assert(not weave.allowed("secret.read"))
for _, key in {"tw.bindings", "tw.options"} do
	assert(not weave.storage.write(key, "forged") and not weave.storage.read(key))
end
if weave.storage.read("secret") == "old" then weave.test.add(5) end
weave.on("options.changed", function(_, value) weave.test.add(value) end)
)");
	F.Reload();
	CHECK(P.Active("tool") && P.Options("tool")[0].m_Value == 10 && F.m_Result == 0);
	const auto Current = P.Catalog().Find("tool")->m_Digest;
	const auto Other = P.Catalog().Find("other")->m_Digest;
	CHECK(Current != Original && !P.Catalog().Find("tool")->Allows("secret.read"));
	CHECK(F.m_Catalog.Refresh() && F.m_Catalog.Write("tool", "kept", "new"));
	const auto Sources = P.Migrations("tool");
	CHECK(Sources.size() == 1 && Sources[0].m_Digest == Original);
	CHECK(Sources[0].m_Options == 1 && Sources[0].m_Private == 1 && Sources[0].m_Bindings);
	CHECK(!P.Migrate("tool", Current, Other, false, true));
	CHECK(!P.Migrate("tool", Current, "../old", false, true));
	CHECK(!P.Migrate("tool", Current, Current, false, true));
	CHECK(!P.Migrate("tool", Other, Original, true, true));
	CHECK(!P.Migrate("tool", Current, Original, false, false));
	CHECK(P.Migrate("tool", Current, Original, true, false));
	CHECK(P.Options("tool")[0].m_Value == 42 && P.Options("tool")[1].m_Value == 1 && F.m_Result == 42);
	std::string Value;
	CHECK(!P.ReadSetting("tool", "secret", Value) && !P.ReadSetting("tool", "tw.bindings", Value));
	CHECK(P.Migrate("tool", Current, Original, false, false, true));
	P.Pump();
	CHECK(P.ReadSetting("tool", "tw.bindings", Value) && Value == "tool.go 52 0\n");
	CHECK(!P.ReadSetting("tool", "secret", Value));
	CHECK(P.Migrate("tool", Current, Original, false, true));
	P.Pump();
	CHECK(P.Active("tool") && F.m_Result == 47 && P.Migrations("tool").empty());
	CHECK(P.ReadSetting("tool", "kept", Value) && Value == "new");
	CHECK(P.ReadSetting("tool", "secret", Value) && Value == "old" && !P.ReadSetting("tool", "unrelated", Value));
	CHECK(!P.Catalog().Find("tool")->Allows("secret.read"));
	F.Script("tool", Old);
	F.Reload();
	CHECK(P.Options("tool")[1].m_Value == 3 && P.ReadSetting("tool", "kept", Value) && Value == "old");
}

void MergeOptionsAcrossIds(const fs::path &Root)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	F.Script("old.a", R"(-- permissions=secret.read
-- actions=send|发送
weave.options.slider("size", "尺寸", 2, 1, 100)
weave.options.slider("hidden", "未声明迁移", 3, 1, 10)
weave.options.slider("private_size", "受限选项", 6, 1, 10)
weave.options.slider("count", "超界选项", 90, 1, 100)
)");
	F.Script("old.b", "weave.options.slider('size', '大小', 3, 1, 100)");
	F.Script("unrelated", "weave.options.slider('size', '大小', 2, 1, 100)");
	P.Start();
	const auto OldA = P.Catalog().Find("old.a")->m_Digest;
	const auto OldB = P.Catalog().Find("old.b")->m_Digest;
	const auto Other = P.Catalog().Find("unrelated")->m_Digest;
	CHECK(P.Permission("old.a", OldA, "secret.read", true));
	P.Pump();
	CHECK(P.SetOption("old.a", "size", 44) && P.SetOption("old.b", "size", 17));
	CHECK(P.SetOption("unrelated", "size", 13) && P.WriteBindings("old.a", "send 52 0\n"));
	CHECK(F.m_Catalog.Refresh() && F.m_Catalog.Write("old.a", "personal", "secret"));
	// 模拟旧插件已经被移出安装目录，玩家的旧记录仍保留。
	CHECK(fs::remove(Root / "mods" / "old.a.luau"));
	CHECK(fs::remove(Root / "mods" / "old.b.luau"));
	F.Script("merged", R"(-- imports=old.a|size|first,old.b|size|second,old.a|private_size|locked,old.a|count|count
-- permissions=secret.read
-- actions=send|发送
-- needs=locked|secret.read
weave.options.slider("first", "尺寸一", 1, 1, 50)
weave.options.slider("second", "尺寸二", 2, 1, 50)
weave.options.slider("hidden", "未声明", 1, 1, 10)
weave.options.slider("locked", "受限", 1, 1, 10)
weave.options.slider("count", "超界", 1, 1, 10)
assert(not weave.storage.read("personal"))
assert(not weave.migrate and not weave.storage.history and not weave.storage.migrate)
weave.on("options.changed", function(_, value) weave.test.add(value) end)
)");
	F.Reload();
	CHECK(P.Active("merged") && !P.Catalog().Find("old.a"));
	const auto Digest = P.Catalog().Find("merged")->m_Digest;
	CHECK(!P.Catalog().Find("merged")->Allows("secret.read"));
	auto Sources = P.Migrations("merged");
	CHECK(Sources.size() == 2 && P.Options("merged")[0].m_Value == 1);
	for(const auto &Source : Sources)
	{
		CHECK(Source.m_FromId == "old.a" ? Source.m_Digest == OldA : Source.m_FromId == "old.b" && Source.m_Digest == OldB);
		CHECK(Source.m_Options == 1 && !Source.m_Private && !Source.m_Bindings);
	}
	CHECK(!P.Migrate("merged", Digest, OldA, true, false));
	CHECK(!P.Migrate("merged", Digest, OldA, true, false, false, "../old.a"));
	CHECK(!P.Migrate("merged", Digest, Other, true, false, false, "unrelated"));
	CHECK(!P.Migrate("merged", Digest, OldB, true, false, false, "old.a"));
	CHECK(!P.Migrate("merged", Digest, OldA, true, true, false, "old.a"));
	CHECK(!P.Migrate("merged", Digest, OldA, true, false, true, "old.a"));
	CHECK(P.Options("merged")[0].m_Value == 1 && F.m_Result == 0);
	CHECK(P.Migrate("merged", Digest, OldA, true, false, false, "old.a"));
	CHECK(P.Migrate("merged", Digest, OldB, true, false, false, "old.b"));
	CHECK(P.Migrations("merged").empty() && F.m_Result == 61);
	F.Reload();
	CHECK(P.Options("merged")[0].m_Value == 44 && P.Options("merged")[1].m_Value == 17);
	CHECK(P.Options("merged")[2].m_Value == 1 && P.Options("merged")[3].m_Value == 1 && P.Options("merged")[4].m_Value == 1);
	std::string Value;
	CHECK(!P.ReadSetting("merged", "personal", Value) && !P.ReadSetting("merged", "tw.bindings", Value));
	CHECK(P.Permission("merged", Digest, "secret.read", true));
	P.Pump();
	Sources = P.Migrations("merged");
	CHECK(Sources.size() == 1 && Sources[0].m_FromId == "old.a" && Sources[0].m_Options == 1);
	CHECK(P.Migrate("merged", Digest, OldA, true, false, false, "old.a"));
	CHECK(P.Options("merged")[3].m_Value == 6 && F.m_Result == 67);
	CHECK(F.m_Catalog.Read("old.a", "personal", Value) && Value == "secret");
}

void MissingMergeSourceAndUnreadablePolicy(const fs::path &Root)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	F.Script("old", "weave.options.slider('size', '大小', 1, 1, 10)");
	F.Script("merged", "-- imports=old|size|amount\nweave.options.slider('amount', '数量', 1, 1, 10)");
	P.Start();
	CHECK(P.SetOption("old", "size", 8));
	const auto Old = P.Catalog().Find("old")->m_Digest;
	const auto Digest = P.Catalog().Find("merged")->m_Digest;
	CHECK(P.Migrations("merged").size() == 1);
	CHECK(fs::remove(Root / "storage" / ("mod-old-" + Old + ".dat")));
	CHECK(P.Migrations("merged").empty() && !P.Migrate("merged", Digest, Old, true, false, false, "old"));
	CHECK(P.SetOption("old", "size", 9) && P.Migrations("merged").size() == 1);
	Write(Root / "policy" / "mods.ini", "invalid\n");
	CHECK(P.Migrations("merged").empty() && !P.Migrate("merged", Digest, Old, true, false, false, "old"));
	CHECK(P.Options("merged")[0].m_Value == 1);
	std::string Value;
	CHECK(!P.ReadSetting("merged", "tw.options", Value));
}

void MergeHistorySharesItsReadLimit(const fs::path &Root)
{
	CFixture F(Root);
	F.Script("merged", "-- earlier version");
	F.Script("old.b", "-- single version");
	CHECK(F.m_Catalog.Refresh());
	CHECK(F.m_Catalog.Write("merged", "tw.options", "amount=2\n"));
	CHECK(F.m_Catalog.Write("old.b", "tw.options", "size=3\n"));
	for(int i = 0; i < 33; ++i)
	{
		F.Script("old.a", "-- revision " + std::to_string(i));
		CHECK(F.m_Catalog.Refresh() && F.m_Catalog.Write("old.a", "tw.options", "size=4\n"));
	}
	F.Script("merged", "-- imports=old.a|size|amount,old.b|size|amount\nweave.options.slider('amount', '数量', 1, 1, 10)");
	F.m_Platform.Start();
	const auto Sources = F.m_Platform.Migrations("merged");
	CHECK(Sources.size() == 33);
	size_t Same = 0, A = 0, B = 0;
	for(const auto &Source : Sources)
	{
		if(Source.m_FromId == "merged")
			++Same;
		else if(Source.m_FromId == "old.a")
			++A;
		else if(Source.m_FromId == "old.b")
			++B;
	}
	CHECK(Same == 1 && A == 31 && B == 1);
}

void CombinedMigrationRestartsOwnerAndConsumers(const fs::path &Root)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	F.Script("tool", "weave.options.slider('size', '尺寸', 3, 1, 10)");
	P.Start();
	const auto Original = P.Catalog().Find("tool")->m_Digest;
	CHECK(P.SetOption("tool", "size", 9) && F.m_Catalog.Refresh());
	CHECK(F.m_Catalog.Write("tool", "archive", "old"));
	F.Script("tool", R"(
local size = weave.options.slider("size", "尺寸", 3, 1, 10)
local cached = weave.storage.read("archive")
if cached == "old" then weave.test.add(size) end
weave.on("options.changed", function()
	weave.storage.write("archive", cached or "empty")
end)
)");
	F.Script("consumer", "-- requires=tool\nweave.test.add(10)");
	F.Script("unrelated", "weave.test.add(100)");
	F.Reload();
	CHECK(F.m_Result == 110);
	const auto Current = P.Catalog().Find("tool")->m_Digest;
	CHECK(P.Migrate("tool", Current, Original, true, true));
	CHECK(!P.Migrate("tool", Current, Original, true, true) && !P.SetOption("tool", "size", 1));
	P.Pump();
	CHECK(P.Active("tool") && P.Active("consumer") && P.Active("unrelated"));
	CHECK(F.m_Result == 129 && P.Options("tool")[0].m_Value == 9);
	std::string Value;
	CHECK(P.ReadSetting("tool", "archive", Value) && Value == "old");
}

void MigrationAtomicity(const fs::path &Root)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	const std::string Script = "weave.options.slider('size', '尺寸', 3, 1, 10)\n";
	F.Script("tool", Script);
	P.Start();
	const auto Original = P.Catalog().Find("tool")->m_Digest;
	CHECK(P.SetOption("tool", "size", 9) && F.m_Catalog.Refresh());
	CHECK(F.m_Catalog.Write("tool", "old", std::string(40000, 'a')));
	F.Script("tool", Script + "-- v2");
	F.Reload();
	const auto Current = P.Catalog().Find("tool")->m_Digest;
	CHECK(F.m_Catalog.Refresh() && F.m_Catalog.Write("tool", "new", std::string(40000, 'b')));
	CHECK(P.Migrations("tool").size() == 1);
	CHECK(!P.Migrate("tool", Current, Original, true, true));
	std::string Value;
	CHECK(P.Options("tool")[0].m_Value == 3 && !P.ReadSetting("tool", "tw.options", Value));
	CHECK(!P.ReadSetting("tool", "old", Value) && P.ReadSetting("tool", "new", Value) && Value.size() == 40000);
	F.Script("tool", Script + "-- v3");
	CHECK(!P.Migrate("tool", Current, Original, true, false));
	CHECK(P.Options("tool")[0].m_Value == 3 && !P.ReadSetting("tool", "tw.options", Value));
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

void RequiredPermissionLifecycle(const fs::path &Root)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	F.Script("tool", R"(-- default=0
-- permissions=secret.read,custom.feature
-- required=secret.read
-- needs=amount|custom.feature
weave.options.slider("amount", "数量", 3, 1, 10)
weave.test.add(weave.test.secret())
)");
	F.Script("consumer", "-- requires=tool\nweave.test.add(1)");
	P.Start();
	const auto First = P.Generation();
	const auto Digest = P.Catalog().Find("tool")->m_Digest;
	P.Command("enable", "tool");
	P.Pump();
	CHECK(!P.Active("tool") && !P.Active("consumer") && F.m_Result == 0);
	CHECK(!P.Review("tool", Digest, {}, true));
	CHECK(P.Review("tool", Digest, {"secret.read"}, true));
	CHECK(!P.Review("tool", Digest, {"secret.read", "custom.feature"}, false));
	CHECK(!P.Active("tool") && F.m_Result == 0);
	P.Pump();
	CHECK(P.Generation() == First + 1 && P.Active("tool") && P.Active("consumer") && F.m_Result == 124);
	CHECK(!P.SetOption("tool", "amount", 8) && P.Options("tool")[0].m_Value == 3);
	struct SProbe
	{
		tw::CPlatform *m_pPlatform;
		bool m_Kept = false;
	};
	SProbe Probe{&P};
	P.SetBeforeReload([](void *p, bool) {
		auto &State = *static_cast<SProbe *>(p);
		State.m_Kept = State.m_pPlatform->RefreshingPermissions("tool");
	}, &Probe);
	CHECK(P.Review("tool", Digest, {"secret.read", "custom.feature"}, false));
	P.Pump();
	CHECK(Probe.m_Kept && !P.RefreshingPermissions("tool") && P.SetOption("tool", "amount", 8));
	CHECK(P.Review("tool", Digest, {}, false));
	P.Pump();
	CHECK(!Probe.m_Kept && !P.Active("tool") && !P.Active("consumer"));
	CHECK(P.Catalog().Find("tool")->MissingRequired() && !P.Error("tool").empty());
	P.SetBeforeReload(nullptr, nullptr);
	const auto BeforeFailure = P.Generation();
	Write(Root / "policy" / "mods.ini", "invalid\n");
	P.Command("scan");
	P.Pump();
	CHECK(P.Generation() == BeforeFailure + 1 && !P.Catalog().Error().empty() && !P.Active("tool"));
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

void BinaryRuntime(const fs::path &Root, const fs::path &Library)
{
	CFixture F(Root);
	auto &P = F.m_Platform;
	const auto Runtime = Root / "mods" / "runtime";
	const auto User = Root / "mods" / "script";
	Write(Runtime / "manifest.ini", "id=test.runtime\nlibrary=language.dll\n");
	Write(User / "manifest.ini", "id=sample\nruntime=test.runtime\nrequires=test.runtime\nscript=program.bin\n");
	Write(User / "program.bin", std::string_view("\0\xff\0", 3));
	fs::copy_file(Library, Runtime / "language.dll");
	P.Start();
	const auto DllDigest = P.Catalog().Find("test.runtime")->m_Digest;
	const auto ProgramDigest = P.Catalog().Find("sample")->m_Digest;
	CHECK(!P.Active("test.runtime") && !P.Active("sample"));
	CHECK(P.ReviewNative("test.runtime", DllDigest, true));
	CHECK(!P.ReviewNative("test.runtime", DllDigest, true));
	P.Pump();
	CHECK(P.Active("test.runtime") && !P.Active("sample") && P.Catalog().Find("sample")->MissingRequired());
	CHECK(P.Review("sample", ProgramDigest, {"runtime.test.runtime"}, true));
	P.Pump();
	CHECK(P.Active("sample"));
	P.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 257);
	CHECK(P.ReviewNative("test.runtime", DllDigest, false));
	P.Pump();
	CHECK(!P.Active("test.runtime") && !P.Active("sample"));
	P.Emit("update", {TwNumber(2)});
	CHECK(F.m_Result == 257);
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
		ExplicitMigration(Root / "migration");
		MergeOptionsAcrossIds(Root / "merged_options");
		MissingMergeSourceAndUnreadablePolicy(Root / "missing_options");
		MergeHistorySharesItsReadLimit(Root / "options_history");
		CombinedMigrationRestartsOwnerAndConsumers(Root / "migration_reload");
		MigrationAtomicity(Root / "migration_failure");
		IsolationAndReload(Root / "isolation");
		ServicesAndGrants(Root / "services");
		TogglePreservesState(Root / "toggle");
		DiscoverChanges(Root / "scan");
		SelectedPanel(Root / "panel");
		CallbackFailure(Root / "failure");
		PermissionReview(Root / "review");
		RequiredPermissionLifecycle(Root / "required");
		Slots(Root / "slots");
		NativeMod(Root / "native", argv[1]);
		ForeignRuntime(Root / "runtime", argv[2], argv[3]);
		BinaryRuntime(Root / "binary", argv[2]);
		std::cout << "TeeWeave integration tests passed\n";
		return 0;
	}
	catch(const std::exception &e)
	{
		std::cerr << e.what() << '\n';
		return 1;
	}
}
