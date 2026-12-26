#include "catalog.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <iostream>

namespace
{
using namespace std::literals;

class CConsoleEncoding
{
	const UINT m_Previous = GetConsoleOutputCP();

public:
	CConsoleEncoding()
	{
		if(m_Previous)
			SetConsoleOutputCP(CP_UTF8);
	}
	~CConsoleEncoding()
	{
		if(m_Previous)
			SetConsoleOutputCP(m_Previous);
	}
};

void Usage()
{
	std::cout <<
		"TeeWeave Mod 管理器\n"
		"  twctl list                          查看发现的 Mod\n"
		"  twctl info ID                       查看文件、摘要、依赖、权限和替换选择\n"
		"  twctl enable|disable ID             启用或禁用\n"
		"  twctl trust ID [SHA256]             信任指定 DLL，省略摘要时需交互确认\n"
		"  twctl revoke ID [SHA256]            撤销原生信任\n"
		"  twctl grant|deny ID PERMISSION      允许或撤销一项声明的权限\n"
		"  twctl select SLOT ID|original|auto  指定替换者、强制原版或恢复自动选择\n"
		"示例：twctl info test.backend\n"
		"      twctl select backend original\n"
		"原生 DLL 与客户端具有相同系统权限，请先核实来源。管理器只读取文件，不执行 Mod。\n";
}

void Print(const tw::CCatalog &Catalog, const tw::SMod &Mod, bool Details)
{
	std::cout << (Mod.m_Id.empty() ? "<invalid>" : Mod.m_Id) << "  "
		  << (Mod.m_Native ? "DLL" : Mod.m_Runtime) << "  "
		  << (Mod.m_Error.empty() ? "可加载" : Mod.m_Error) << "  " << Mod.m_Name << '\n';
	if(!Details && !Mod.m_Id.empty())
		return;
	const auto Path = (Mod.m_Path.parent_path().filename() / Mod.m_Path.filename()).generic_u8string();
	std::cout << "  文件  " << std::string_view(reinterpret_cast<const char *>(Path.data()), Path.size()) << '\n'
		  << "  启用设置  " << (Mod.m_Enabled ? "开" : "关") << '\n'
		  << "  SHA-256  " << Mod.m_Digest << '\n';
	if(!Mod.m_ManifestDigest.empty())
		std::cout << "  清单 SHA-256  " << Mod.m_ManifestDigest << '\n';
	if(!Mod.m_Version.empty())
		std::cout << "  版本  " << Mod.m_Version << '\n';
	if(!Mod.m_Category.empty())
		std::cout << "  分类  " << Mod.m_Category << '\n';
	if(!Mod.m_Author.empty())
		std::cout << "  作者  " << Mod.m_Author << '\n';
	if(!Mod.m_Description.empty())
		std::cout << "  简介  " << Mod.m_Description << '\n';
	if(!Mod.m_Usage.empty())
		std::cout << "  使用  " << Mod.m_Usage << '\n';
	if(!Mod.m_Build.empty())
		std::cout << "  构建  " << Mod.m_Build << '\n';
	if(Mod.m_Native)
		std::cout << "  原生信任  " << (Mod.m_Trusted ? "已信任此摘要" : "未信任") << '\n';
	for(const auto &Id : Mod.m_vRequires)
		std::cout << "  依赖  " << Id << '\n';
	for(const auto &Id : Mod.m_vConflicts)
		std::cout << "  可能冲突  " << Id << '\n';
	for(const auto &[From, Keys] : Mod.m_Imports)
		for(const auto &[Key, Old] : Keys)
			std::cout << "  可选导入  " << From << "  " << Old << " -> " << Key << '\n';
	for(const auto &Permission : Mod.m_vPermissions)
		std::cout << (Mod.Required(Permission) ? "  必要权限  " : "  可选权限  ") << Permission
			  << (Mod.Allows(Permission) ? "  已授予" : "  未授予") << '\n';
	for(const auto &[Action, Label] : Mod.m_vActions)
		std::cout << "  按键动作  " << Label << "  " << Action << '\n';
	for(const auto &[Key, Label] : Mod.m_vTexts)
		std::cout << "  文本参数  " << Label << "  " << Key << '\n';
	for(const auto &Slot : Mod.m_vReplaces)
	{
		const auto Choice = Catalog.Selected(Slot);
		std::cout << "  替换  " << Slot << "  当前选择 " << (Choice.empty() ? "原版"sv : Choice) << '\n';
	}
}

int Main(int argc, char **argv)
{
	const std::string_view Command = argc < 2 ? "help" : argv[1];
	if(Command == "help" || Command == "--help" || Command == "-h")
	{
		Usage();
		return 0;
	}
	tw::CCatalog Catalog(tw::CCatalog::DefaultRoot());
	if(!Catalog.Refresh())
	{
		std::cerr << "读取失败：" << Catalog.Error() << '\n';
		return 1;
	}
	if(argc == 2 && Command == "list")
	{
		if(Catalog.Mods().empty())
			std::cout << "未找到 Mod。请将脚本或带 manifest.ini 的目录放入客户端旁的 TeeWeave/mods/。\n";
		for(const auto &Mod : Catalog.Mods())
			Print(Catalog, Mod, false);
		return 0;
	}
	if(argc < 3 || argc > 4)
	{
		Usage();
		return 2;
	}
	const std::string_view Id = argv[2];
	const std::string_view Arg = argc < 4 ? "" : argv[3];
	const auto *pMod = Catalog.Find(Id);
	bool Updated = false;
	if(Command == "select" && argc == 4 && !Arg.empty())
		Updated = Arg == "auto" ? Catalog.ResetSelection(Id) : Catalog.Select(Id, Arg == "original" ? ""sv : Arg);
	else if(!pMod)
	{
		std::cerr << "找不到唯一的 Mod ID，请运行 twctl list 核对。\n";
		return 1;
	}
	else if(Command == "info" && argc == 3)
	{
		Print(Catalog, *pMod, true);
		return 0;
	}
	else if((Command == "enable" || Command == "disable") && argc == 3)
		Updated = Catalog.SetEnabled(Id, Command == "enable");
	else if((Command == "grant" || Command == "deny") && argc == 4)
		Updated = Catalog.Grant(Id, Arg, Command == "grant");
	else if(Command == "trust" || Command == "revoke")
	{
		if(!pMod->m_Native || pMod->m_Digest.empty())
		{
			std::cerr << "仅可管理原生 DLL 的信任。\n";
			return 1;
		}
		if(argc == 4)
		{
			std::string Digest(Arg);
			for(char &C : Digest)
				if(C >= 'A' && C <= 'F')
					C = static_cast<char>(C - 'A' + 'a');
			if(Digest != pMod->m_Digest)
			{
				std::cerr << "SHA-256 与当前文件不一致，未修改信任。\n";
				return 1;
			}
		}
		if(Command == "trust")
		{
			Print(Catalog, *pMod, true);
			std::cout << "警告：原生 DLL 可以读写私人文件、访问网络或导致客户端崩溃。请先核实来源和完整摘要。\n";
			if(argc == 3)
			{
				DWORD Mode = 0;
				if(!GetConsoleMode(GetStdHandle(STD_INPUT_HANDLE), &Mode))
				{
					std::cerr << "非交互环境必须提供完整 SHA-256。\n";
					return 1;
				}
				std::cout << "输入 TRUST 确认信任这份 DLL，其他输入取消： " << std::flush;
				std::string Reply;
				if(!std::getline(std::cin, Reply) || Reply != "TRUST")
				{
					std::cout << "已取消。\n";
					return 1;
				}
			}
		}
		Updated = Catalog.Trust(Id, Command == "trust" ? std::string_view(pMod->m_Digest) : ""sv);
	}
	else
	{
		Usage();
		return 2;
	}
	if(!Updated)
	{
		std::cerr << "设置失败：" << Catalog.Error() << '\n';
		return 1;
	}
	std::cout << "已保存。请重新启动客户端以应用设置。\n";
	return 0;
}
}

int main(int argc, char **argv)
{
	CConsoleEncoding Encoding;
	try
	{
		return Main(argc, argv);
	}
	catch(const std::exception &)
	{
		std::cerr << "无法读取客户端目录或 Mod 文件。\n";
		return 1;
	}
}
