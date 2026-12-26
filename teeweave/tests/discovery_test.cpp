#include <core/discovery.h>
#include <stdexcept>
#include <iostream>

namespace
{
void Check(bool Pass, int Line)
{
	if(!Pass)
		throw std::runtime_error("discovery at line " + std::to_string(Line));
}
#define CHECK(X) Check(X, __LINE__)

void DiscoverBeforeActivation()
{
	tw::SMod Mod;
	Mod.m_Id = "qm.practice";
	Mod.m_Name = "Qm 本地练习";
	Mod.m_Category = "练习与保护";
	Mod.m_Description = "在地图练习并保存位置";
	Mod.m_Parameters = "存点槽、冻结等待";
	Mod.m_Usage = "选择存点槽后按下快捷键";
	Mod.m_vActions.emplace_back("qm.save", "存点");
	Mod.m_vTexts.emplace_back("target", "目标玩家");
	Mod.m_vPermissions = {"game.bind"};
	Mod.m_vConflicts = {"qm.old-practice"};
	Mod.m_Source = "not_visible";
	const tw::SListing Entry(Mod, {});
	CHECK(Entry.m_Source == "Qm");
	CHECK(Entry.Matches(tw::SListing::Terms("  QM    存点  Game.BIND ")));
	CHECK(Entry.Matches(tw::SListing::Terms("练习与保护 地图 玩家 qm.SAVE")));
	CHECK(Entry.Matches(tw::SListing::Terms("冻结等待 Practice")));
	CHECK(Entry.Matches(tw::SListing::Terms("QM_Practice QM-SAVE")));
	CHECK(Entry.Matches(tw::SListing::Terms("qmoldpractice 练习")));
	CHECK(!Entry.Matches(tw::SListing::Terms("qm.practice.unknown")));
	CHECK(!Entry.Matches(tw::SListing::Terms("___")));
	CHECK(!Entry.Matches(tw::SListing::Terms("地图   拖尾")));
	CHECK(!Entry.Matches(tw::SListing::Terms("not_visible")));
	CHECK(Entry.Matches(tw::SListing::Terms(" ")));
	tw::SOption Zoom{};
	Zoom.m_Label = "镜头倍率";
	CHECK(tw::SListing(Mod, {&Zoom, 1}).Matches(tw::SListing::Terms("倍率")));
}

void StageGrants()
{
	tw::SMod Mod;
	Mod.m_vPermissions = {"game.bind", "camera.control"};
	Mod.m_vRequired = {"game.bind"};
	tw::SGrantSelection Stage;
	Stage.Start(Mod, true);
	CHECK(Stage.NeedsReview(Mod) && Stage.Contains("game.bind") && !Stage.Contains("camera.control"));
	CHECK(!Stage.Toggle(Mod, "game.bind") && !Stage.Toggle(Mod, "not.requested"));
	CHECK(Stage.Toggle(Mod, "camera.control") && Stage.Contains("camera.control"));
	CHECK(!Mod.Allows("camera.control") && !Mod.Allows("game.bind"));
	Stage.Start(Mod, false);
	CHECK(Stage.m_vGranted.empty() && Stage.Toggle(Mod, "game.bind"));
	CHECK(Stage.Toggle(Mod, "game.bind") && Stage.m_vGranted.empty());
	tw::SMod Native;
	Native.m_Native = true;
	CHECK(Stage.NeedsReview(Native));
}
}
int main()
{
	try
	{
		DiscoverBeforeActivation();
		StageGrants();
		return 0;
	}
	catch(const std::exception &Error)
	{
		std::cerr << Error.what() << '\n';
		return 1;
	}
}
