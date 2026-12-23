#include "catalog.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>

namespace
{
namespace fs = std::filesystem;

void Check(bool Result, int Line)
{
	if(!Result)
		throw std::runtime_error("catalog check failed at line " + std::to_string(Line));
}
#define VERIFY_RESULT(Expr) Check((Expr), __LINE__)

class CFixture
{
	const fs::path m_Base = fs::current_path() / "tmp" / "tests";

public:
	const fs::path m_Root;
	tw::CCatalog m_Catalog;

	explicit CFixture(const char *pName) :
		m_Root(m_Base / ("catalog-" + std::to_string(GetCurrentProcessId()) + "-" + pName)),
		m_Catalog(m_Root)
	{
		fs::create_directories(m_Base);
		VERIFY_RESULT(fs::create_directory(m_Root));
		VERIFY_RESULT(m_Catalog.Refresh());
	}
	~CFixture()
	{
		std::error_code Error;
		if(m_Root.is_absolute() && m_Root.parent_path() == m_Base && m_Root.filename().wstring().starts_with(L"catalog-"))
			fs::remove_all(m_Root, Error);
	}
	void Install(const fs::path &File, std::string_view Text)
	{
		const auto Path = m_Root / "mods" / File;
		fs::create_directories(Path.parent_path());
		std::ofstream Out(Path, std::ios::binary);
		Out.write(Text.data(), static_cast<std::streamsize>(Text.size()));
		Out.close();
		VERIFY_RESULT(Out.good());
	}
	const tw::SMod &Mod(std::string_view Id) const
	{
		const auto *pMod = m_Catalog.Find(Id);
		VERIFY_RESULT(pMod != nullptr);
		return *pMod;
	}
};

void SingleFileDiscovery()
{
	CFixture F("single");
	auto &C = F.m_Catalog;
	F.Install("Speed.luau", "return 1");
	F.Install(L"\u62d6\u5c3e.luau", "return 2");
	F.Install("a.luau", "\xef\xbb\xbf--!strict\r\n-- id=author.stats\r\n-- name=Stats\r\nreturn 3");
	F.Install("unlisted.dll", "not a library");
	VERIFY_RESULT(C.Refresh());
	VERIFY_RESULT(C.Mods().size() == 3 && C.Order().size() == 3);
	VERIFY_RESULT(F.Mod("speed").m_Source == "return 1");
	VERIFY_RESULT(F.Mod("author.stats").m_Name == "Stats");
	VERIFY_RESULT(F.Mod("author.stats").m_Runtime == "luau");
	VERIFY_RESULT(!F.Mod("author.stats").m_Trusted);
	VERIFY_RESULT(C.SetEnabled("speed", false));
	tw::CCatalog Next(F.m_Root);
	VERIFY_RESULT(Next.Refresh());
	VERIFY_RESULT(!Next.Find("speed")->m_Enabled && Next.Order().size() == 2);
}

void DependencyOrderingAndFailures()
{
	CFixture F("deps");
	auto &C = F.m_Catalog;
	F.Install("a.luau", "-- requires=z");
	F.Install("z.luau", "-- requires=q");
	F.Install("q.luau", "return");
	F.Install("cycle1.luau", "-- requires=cycle2");
	F.Install("cycle2.luau", "-- requires=cycle1");
	F.Install("missing.luau", "-- requires=unavailable");
	F.Install("duplicate.luau", "-- id=dupe");
	F.Install("dupe.luau", "return");
	F.Install("blocked.luau", "-- requires=dupe");
	VERIFY_RESULT(C.Refresh() && C.Order().size() == 3);
	VERIFY_RESULT(C.Mods()[C.Order()[0]].m_Id == "q");
	VERIFY_RESULT(C.Mods()[C.Order()[1]].m_Id == "z");
	VERIFY_RESULT(C.Mods()[C.Order()[2]].m_Id == "a");
	VERIFY_RESULT(!C.Find("dupe") && !C.SetEnabled("dupe", true));
	VERIFY_RESULT(!F.Mod("missing").m_Error.empty());
	VERIFY_RESULT(!F.Mod("cycle2").m_Error.empty());
	VERIFY_RESULT(!F.Mod("blocked").m_Error.empty());
	VERIFY_RESULT(C.SetEnabled("q", false) && C.Refresh() && C.Order().empty());
}

void ReplacementSelection()
{
	CFixture F("replace");
	auto &C = F.m_Catalog;
	F.Install("one.luau", "-- replaces=hud,scoreboard");
	F.Install("two.luau", "-- replaces=scoreboard");
	VERIFY_RESULT(C.Refresh() && C.Order().size() == 2);
	VERIFY_RESULT(C.Selected("scoreboard").empty() && C.Selected("hud") == "one");
	VERIFY_RESULT(!C.Select("hud", "two"));
	VERIFY_RESULT(C.Select("scoreboard", "two") && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard") == "two");
	VERIFY_RESULT(C.SetEnabled("two", false) && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard").empty() && C.Selected("hud") == "one");
	VERIFY_RESULT(C.SetEnabled("two", true) && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard") == "two");
	VERIFY_RESULT(C.Select("scoreboard", "") && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard").empty() && C.Order().size() == 2);
	VERIFY_RESULT(C.SetEnabled("two", false) && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard").empty());
	VERIFY_RESULT(C.ResetSelection("scoreboard") && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard") == "one");
}

void ConcurrentManagersKeepIndependentChanges()
{
	CFixture F("managers");
	auto &C = F.m_Catalog;
	F.Install("keys.luau", "-- permissions=input.action");
	F.Install("draw.luau", "return 1");
	tw::CCatalog Other(F.m_Root);
	VERIFY_RESULT(C.Refresh() && Other.Refresh());
	VERIFY_RESULT(C.Grant("keys", "input.action", true));
	VERIFY_RESULT(Other.SetEnabled("draw", false));
	VERIFY_RESULT(C.Refresh() && F.Mod("keys").Allows("input.action") && !F.Mod("draw").m_Enabled);
}

void PermissionRevocationAndUpdates()
{
	CFixture F("grant");
	auto &C = F.m_Catalog;
	const std::string Source = "-- permissions=chat.private, input.action\nreturn 1";
	F.Install("clock.luau", Source);
	F.Install("other.luau", Source);
	VERIFY_RESULT(C.Refresh());
	VERIFY_RESULT(!F.Mod("clock").Allows("input.action"));
	VERIFY_RESULT(!C.Grant("clock", "network", true));
	VERIFY_RESULT(C.Grant("clock", "input.action", true) && C.Refresh());
	VERIFY_RESULT(F.Mod("clock").Allows("input.action"));
	VERIFY_RESULT(!F.Mod("clock").Allows("chat.private"));
	VERIFY_RESULT(!F.Mod("other").Allows("input.action"));
	VERIFY_RESULT(C.Grant("clock", "input.action", false) && C.Refresh());
	VERIFY_RESULT(!F.Mod("clock").Allows("input.action"));
	VERIFY_RESULT(C.Grant("clock", "input.action", true));
	F.Install("clock.luau", Source + "0");
	VERIFY_RESULT(C.Refresh() && !F.Mod("clock").Allows("input.action"));
}

void NativeTrustIsContentBound()
{
	CFixture F("native");
	auto &C = F.m_Catalog;
	F.Install("demo/manifest.ini", "[mod]\nid=test.native\nlibrary=sample.dll\nbuild=dev-1\n");
	F.Install("demo/sample.dll", "abc");
	VERIFY_RESULT(C.Refresh() && C.Order().empty());
	const auto Digest = F.Mod("test.native").m_Digest;
	VERIFY_RESULT(Digest == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
	VERIFY_RESULT(!C.Trust("test.native", Digest.substr(0, 8)));
	VERIFY_RESULT(C.Trust("test.native", Digest) && C.Refresh());
	VERIFY_RESULT(C.Order().size() == 1 && F.Mod("test.native").m_Trusted);
	VERIFY_RESULT(F.Mod("test.native").m_Build == "dev-1");
	F.Install("demo/sample.dll", "changed");
	VERIFY_RESULT(C.LoadNative(F.Mod("test.native")) == nullptr);
	VERIFY_RESULT(C.Refresh() && C.Order().empty());
	VERIFY_RESULT(!F.Mod("test.native").m_Trusted);
	VERIFY_RESULT(!C.Trust("test.native", Digest));
}

void ThirdPartyRuntimeGrant()
{
	CFixture F("runtime");
	auto &C = F.m_Catalog;
	F.Install("lang/manifest.ini", "id=lang\nlibrary=lang.dll");
	F.Install("lang/lang.dll", "placeholder");
	F.Install("widget/manifest.ini", "id=widget\nscript=init.js\nruntime=lang\nrequires=lang");
	F.Install("widget/init.js", "const x = 1");
	VERIFY_RESULT(C.Refresh() && C.Order().empty());
	VERIFY_RESULT(C.Trust("lang", F.Mod("lang").m_Digest) && C.Refresh());
	VERIFY_RESULT(C.Order().size() == 1 && !F.Mod("widget").m_Error.empty());
	VERIFY_RESULT(C.Grant("widget", "runtime.lang", true) && C.Refresh());
	VERIFY_RESULT(C.Order().size() == 2 && C.Mods()[C.Order()[1]].m_Id == "widget");
	VERIFY_RESULT(C.Trust("lang", "") && C.Refresh() && C.Order().empty());
}

void StorageIsolationAndQuota()
{
	CFixture F("storage");
	auto &C = F.m_Catalog;
	F.Install("one.luau", "return");
	F.Install("two.luau", "return");
	VERIFY_RESULT(C.Refresh());
	const std::string Value("a\0b\n=42", 7);
	std::string Out;
	VERIFY_RESULT(C.Write("one", "score", Value));
	VERIFY_RESULT(C.Read("one", "score", Out) && Out == Value);
	VERIFY_RESULT(!C.Read("two", "score", Out) && Out.empty());
	VERIFY_RESULT(!C.Write("one", "../policy/mods.ini", "overwritten"));
	VERIFY_RESULT(!C.Write("one", "too-big", std::string(65537, 'x')));
	VERIFY_RESULT(C.Write("one", "other", std::string(40000, 'x')));
	VERIFY_RESULT(!C.Write("one", "more", std::string(40000, 'y')));
	VERIFY_RESULT(C.Refresh() && C.Read("one", "score", Out) && Out == Value);
	F.Install("one.luau", "return 2");
	VERIFY_RESULT(C.Refresh() && !C.Read("one", "score", Out));
}

void RejectUntrustedPathsAndBytecode()
{
	CFixture F("invalid");
	auto &C = F.m_Catalog;
	F.Install("escape/manifest.ini", "id=escape\nlibrary=../demo.dll");
	F.Install("demo.dll", "not trusted");
	F.Install("double/manifest.ini", "id=double\nscript=a.luau\nlibrary=demo.dll");
	F.Install("bad.luau", "-- id=../bad\n");
	F.Install("binary.luau", std::string_view("a\0b", 3));
	F.Install("clean.luau", "return");
	VERIFY_RESULT(C.Refresh());
	VERIFY_RESULT(C.Mods().size() == 5 && C.Order().size() == 1);
	VERIFY_RESULT(C.Mods()[C.Order()[0]].m_Id == "clean");
}

void LoadTrustedFixture(const fs::path &Dll)
{
	CFixture F("load");
	auto &C = F.m_Catalog;
	F.Install("demo/manifest.ini", "id=demo\nlibrary=sample.dll");
	fs::copy_file(Dll, F.m_Root / "mods/demo/sample.dll");
	VERIFY_RESULT(C.Refresh() && !C.LoadNative(F.Mod("demo")));
	VERIFY_RESULT(C.Trust("demo", F.Mod("demo").m_Digest) && C.Refresh());
	auto *pModule = static_cast<HMODULE>(C.LoadNative(F.Mod("demo")));
	VERIFY_RESULT(pModule);
	VERIFY_RESULT(FreeLibrary(pModule) != 0);
	VERIFY_RESULT(C.Trust("demo", "") && !C.LoadNative(F.Mod("demo")));
}
}

int main(int argc, char **argv)
{
	try
	{
		SingleFileDiscovery();
		DependencyOrderingAndFailures();
		ReplacementSelection();
		ConcurrentManagersKeepIndependentChanges();
		PermissionRevocationAndUpdates();
		NativeTrustIsContentBound();
		ThirdPartyRuntimeGrant();
		StorageIsolationAndQuota();
		RejectUntrustedPathsAndBytecode();
		if(argc == 2)
			LoadTrustedFixture(argv[1]);
		std::cout << "catalog checks passed (" << (argc == 2 ? 10 : 9) << ")\n";
	}
	catch(const std::exception &Error)
	{
		std::cerr << Error.what() << '\n';
		return 1;
	}
	return 0;
}
