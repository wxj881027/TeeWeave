#include "platform.h"
#include "api_docs.h"
#include "registry.h"
#include <luau/runtime.h>
#include <mods/files.h>
#include <teeweave/build.h>

#include <algorithm>
#include <cstdio>

namespace tw
{
namespace
{
bool Backend(const SMod &Mod)
{
	return std::find(Mod.m_vReplaces.begin(), Mod.m_vReplaces.end(), "backend") != Mod.m_vReplaces.end();
}
}

struct CPlatform::SImpl
{
	std::filesystem::path m_Root;
	CCatalog m_Catalog;
	std::function<void(const char *)> m_Logger;
	CRegistry m_Host;
	SMod m_Luau;
	std::vector<std::unique_ptr<SInstance>> m_vInstances;
	std::map<std::string, SInstance *, std::less<>> m_Index;
	std::map<std::string, std::string, std::less<>> m_Errors;
	void (*m_pfnBefore)(void *, bool) = nullptr;
	void *m_pUser = nullptr;
	bool m_Running = false;
	bool m_Reload = false;
	bool m_Refresh = false;
	bool m_Faults = false;

	explicit SImpl(std::filesystem::path Root) :
		m_Root(Root.empty() ? CCatalog::DefaultRoot() : std::move(Root)),
		m_Catalog(m_Root),
		m_Host(m_Catalog, [this](std::string_view Id, const char *pText) {
			Log("[" + std::string(Id) + "] " + pText);
		})
	{
		m_Luau.m_Id = "luau";
		m_Luau.m_Native = true;
		m_Luau.m_Trusted = true;
		m_Host.m_OnFailure = [this](SInstance &Owner, const std::string &Reason) {
			m_Errors[Owner.Id()] = Reason;
			m_Faults = true;
			// 实例按依赖顺序排列。在同一轮事件中立即跳过依赖者，调用栈退出后才清理资源。
			for(auto &p : m_vInstances)
			{
				if(!p->m_Active)
					continue;
				for(const auto &Id : p->m_pMod->m_vRequires)
					if(!Active(Id))
					{
						p->m_Active = false;
						Reject(*p->m_pMod, "inactive dependency: " + Id);
						break;
					}
			}
		};
	}

	void Log(const std::string &Text) const
	{
		if(m_Logger)
			m_Logger(Text.c_str());
		else
			std::fprintf(stderr, "[teeweave] %s\n", Text.c_str());
	}

	bool Active(std::string_view Id) const
	{
		const auto It = m_Index.find(Id);
		return It != m_Index.end() && It->second->m_Active;
	}

	void Stop(SInstance &Instance)
	{
		// 先撤回所有可达的函数指针，再由创建者清理实例，最后释放原生模块。
		m_Host.Remove(Instance);
		m_Index.erase(Instance.Id());
		if(Instance.m_pfnUnload)
		{
			try { Instance.m_pfnUnload(Instance.m_pState); }
			catch(...) { Log(std::string(Instance.Id()) + ": exception during cleanup"); }
		}
		if(Instance.m_pLibrary)
			FreeLibrary(static_cast<HMODULE>(Instance.m_pLibrary));
	}

	void Close()
	{
		if(!m_Running)
			return;
		m_Refresh = false;
		m_Faults = false;
		if(m_pfnBefore)
			m_pfnBefore(m_pUser, true);
		while(!m_vInstances.empty())
		{
			Stop(*m_vInstances.back());
			m_vInstances.pop_back();
		}
		m_Running = false;
		m_Reload = false;
		m_Faults = false;
		m_Errors.clear();
	}

	std::string Load(SInstance &Instance, const SMod &Mod)
	{
		if(&Mod == &m_Luau)
			return TwLuauLoad(&Instance.m_Api, &Instance.m_pState) ? "cannot initialize built-in Luau" : "";
		if(!Mod.m_Build.empty() && Mod.m_Build != TW_BUILD_ID)
			return "requires build " + Mod.m_Build;
		if(Mod.m_Native)
		{
			Instance.m_pLibrary = m_Catalog.LoadNative(Mod);
			if(!Instance.m_pLibrary)
				return m_Catalog.Error().empty() ? "DLL load failed" : m_Catalog.Error();
			const auto Query = reinterpret_cast<TwQuery>(GetProcAddress(static_cast<HMODULE>(Instance.m_pLibrary), "TeeWeavePlugin"));
			const auto *pPlugin = Query ? Query(TW_ABI_MAJOR, TW_ABI_MINOR) : nullptr;
			// 1.0 的最后一个字段是 unload。以后新增字段不能改变这里的最小长度。
			constexpr size_t Prefix = offsetof(TwPlugin, unload) + sizeof(TwUnload);
			if(!pPlugin || pPlugin->size < Prefix || pPlugin->major != TW_ABI_MAJOR ||
				pPlugin->min_minor > TW_ABI_MINOR || !pPlugin->id || Mod.m_Id != pPlugin->id ||
				!pPlugin->load || !pPlugin->unload)
				return "incompatible ABI, entry point or ID";
			Instance.m_pfnUnload = pPlugin->unload;
			if(pPlugin->load(&Instance.m_Api, &Instance.m_pState))
				return "native initialization failed";
		}
		else
		{
			const auto *pRuntime = m_Host.Runtime(Mod.m_Runtime);
			if(!pRuntime)
				return "runtime unavailable: " + Mod.m_Runtime;
			Instance.m_pfnUnload = pRuntime->m_pfnDestroy;
			if(pRuntime->m_pfnCreate(&Instance.m_Api, Mod.m_Source.data(), Mod.m_Source.size(), &Instance.m_pState))
				return Instance.m_LoadMessage.empty() ? "script initialization failed" : "script initialization failed: " + Instance.m_LoadMessage;
			Instance.m_LoadMessage.clear();
		}
		return {};
	}

	void Reject(const SMod &Mod, const std::string &Text)
	{
		m_Errors[Mod.m_Id] = Text;
		Log(Mod.m_Id + ": " + Text);
	}

	void Open(const SMod &Mod)
	{
		if(Backend(Mod))
			return;
		if(m_Index.contains(Mod.m_Id))
		{
			Reject(Mod, "reserved ID");
			return;
		}
		for(const auto &Id : Mod.m_vRequires)
		{
			if(!Active(Id))
			{
				Reject(Mod, "inactive dependency: " + Id);
				return;
			}
		}
		auto pInstance = std::make_unique<SInstance>();
		auto &Instance = *pInstance;
		Instance.m_pHost = &m_Host;
		Instance.m_Record = Mod;
		m_Host.Prepare(Instance);
		std::string Reason;
		try { Reason = Load(Instance, Mod); }
		catch(...) { Reason = "exception in entry point"; }
		Instance.m_Loading = false;
		std::string{}.swap(Instance.m_SavedOptions);
		if(Reason.empty())
			for(const auto &Id : Mod.m_vRequires)
				if(!Active(Id))
				{
					Reason = "inactive dependency: " + Id;
					break;
				}
		if(!Reason.empty() || !Instance.m_Active)
		{
			Stop(Instance);
			Reject(Mod, Reason.empty() ? "callback failed" : Reason);
			return;
		}
		m_Index.emplace(Mod.m_Id, pInstance.get());
		m_vInstances.push_back(std::move(pInstance));
	}

	void Start()
	{
		if(m_Running || m_Root.empty())
			return;
		m_Running = true;
		if(!m_Catalog.Refresh())
		{
			Log("mods disabled: " + m_Catalog.Error());
			return;
		}
		Open(m_Luau);
		for(const auto &Mod : m_Catalog.Mods())
			if(Mod.m_Enabled && !Mod.m_Error.empty())
				Reject(Mod, Mod.m_Error);
		for(const auto Index : m_Catalog.Order())
			Open(m_Catalog.Mods()[Index]);
		Log("TeeWeave " TW_BUILD_ID " | " + std::to_string(m_vInstances.size() - (Active("luau") ? 1 : 0)) +
			" mods active. F1: tw_list, tw_reload, tw_api");
	}

	bool Retained(std::string_view Id) const
	{
		const auto It = m_Index.find(Id);
		return It != m_Index.end() && It->second->m_Retained;
	}

	void DropUnretained()
	{
		for(auto It = m_vInstances.rbegin(); It != m_vInstances.rend(); ++It)
			if(!(*It)->m_Retained)
				Stop(**It);
		std::erase_if(m_vInstances, [](const auto &p) { return !p->m_Retained; });
	}

	void Sweep()
	{
		for(auto &p : m_vInstances)
			p->m_Retained = p->m_Active;
		if(m_pfnBefore)
			m_pfnBefore(m_pUser, !Retained(m_Catalog.Selected("map")));
		m_Faults = false;
		DropUnretained();
	}

	void Refresh()
	{
		CCatalog Next(m_Root);
		if(!Next.Refresh())
		{
			// 策略不可读时不沿用上一次的授权。
			Log("mods disabled: " + Next.Error());
			Close();
			m_Catalog = std::move(Next);
			m_Running = true;
			return;
		}
		// 已有实例按依赖顺序排列。提供者一旦被替换，所有借用其描述符的使用者也要重建。
		for(auto &p : m_vInstances)
		{
			const auto *pNew = Next.Find(p->Id());
			const auto &vRequires = p->m_pMod->m_vRequires;
			p->m_Retained = p->m_Active && (p->m_pMod->m_Id == "luau" ||
				(pNew && *pNew == *p->m_pMod && std::all_of(vRequires.begin(), vRequires.end(),
					[this](const auto &Id) { return Retained(Id); })));
		}
		const auto Map = m_Catalog.Selected("map");
		if(m_pfnBefore)
			m_pfnBefore(m_pUser, Map != Next.Selected("map") || !Retained(Map));
		DropUnretained();
		// 同一份故障代码不因切换无关 Mod 而重试。显式重载、修改、重新启用或依赖变化后允许重试。
		std::erase_if(m_Errors, [&](const auto &Pair) {
			const auto *pOld = m_Catalog.Find(Pair.first);
			const auto *pNew = Next.Find(Pair.first);
			return !pOld || !pNew || *pOld != *pNew || !pNew->m_Error.empty() ||
				std::any_of(pNew->m_vRequires.begin(), pNew->m_vRequires.end(), [this](const auto &Id) { return !Retained(Id); });
		});
		m_Catalog = std::move(Next);
		if(!Active("luau"))
			Open(m_Luau);
		for(const auto &Mod : m_Catalog.Mods())
			if(Mod.m_Enabled && !Mod.m_Error.empty())
				Reject(Mod, Mod.m_Error);
		size_t Order = 0;
		for(const auto Index : m_Catalog.Order())
		{
			const auto &Mod = m_Catalog.Mods()[Index];
			if(!Retained(Mod.m_Id) && !m_Errors.contains(Mod.m_Id))
				Open(Mod);
			if(auto It = m_Index.find(Mod.m_Id); It != m_Index.end())
				It->second->m_Order = ++Order;
		}
		std::sort(m_vInstances.begin(), m_vInstances.end(), [](const auto &A, const auto &B) { return A->m_Order < B->m_Order; });
		m_Host.SortListeners();
		m_Refresh = false;
	}

	void List() const
	{
		Log("TeeWeave " TW_VERSION " / DDNet " TW_DDNET_VERSION " / SDK ABI " + std::to_string(TW_ABI_MAJOR) + "." + std::to_string(TW_ABI_MINOR) + " / " TW_BUILD_ID);
		for(const auto &Mod : m_Catalog.Mods())
		{
			std::string State = Mod.m_Error;
			if(State.empty())
			{
				const auto It = m_Errors.find(Mod.m_Id);
				if(It != m_Errors.end())
					State = It->second;
				else if(Backend(Mod))
					State = "backend selection applies on restart";
				else
					State = Active(Mod.m_Id) ? "active" : "failed";
			}
			Log(Mod.m_Id + " | " + State + " | " + Mod.m_Name);
		}
		for(const char *pSlot : {"hud", "scoreboard", "map", "backend", "manager"})
		{
			const auto Id = m_Catalog.Selected(pSlot);
			Log(std::string(pSlot) + " = " + (Id.empty() ? "original" : std::string(Id)));
		}
	}
};

CPlatform::CPlatform(std::filesystem::path Root) : m_pImpl(std::make_unique<SImpl>(std::move(Root))) {}
CPlatform::~CPlatform()
{
	// 异常退出清理时，游戏组件的销毁可能已经开始。
	m_pImpl->m_pfnBefore = nullptr;
	m_pImpl->m_Logger = {};
	Shutdown();
}
void CPlatform::SetLogger(std::function<void(const char *)> Logger) { m_pImpl->m_Logger = std::move(Logger); }
void CPlatform::SetBeforeReload(void (*pfnBefore)(void *, bool), void *pUser)
{
	m_pImpl->m_pfnBefore = pfnBefore;
	m_pImpl->m_pUser = pUser;
}
void CPlatform::Start() { m_pImpl->Start(); }
void CPlatform::Shutdown() { m_pImpl->Close(); }
void CPlatform::Reload() { m_pImpl->m_Reload = true; }
void CPlatform::Pump()
{
	if(!m_pImpl->m_Running || !m_pImpl->m_Host.Idle())
		return;
	if(m_pImpl->m_Reload)
	{
		Shutdown();
		Start();
	}
	else
	{
		if(m_pImpl->m_Faults)
			m_pImpl->Sweep();
		if(m_pImpl->m_Refresh)
			m_pImpl->Refresh();
	}
}
const CCatalog &CPlatform::Catalog() const { return m_pImpl->m_Catalog; }
std::string_view CPlatform::Error(std::string_view Id) const
{
	const auto It = m_pImpl->m_Errors.find(Id);
	return It != m_pImpl->m_Errors.end() ? std::string_view(It->second) : std::string_view{};
}
std::span<const SOption> CPlatform::Options(std::string_view Id) const
{
	const auto It = m_pImpl->m_Index.find(Id);
	if(It == m_pImpl->m_Index.end() || !It->second->m_Active)
		return {};
	return It->second->m_vOptions;
}

bool CPlatform::SetOption(std::string_view Id, std::string_view Key, int Value)
{
	return !Key.empty() && ApplyOptions(Id, Key, Value);
}

bool CPlatform::ResetOptions(std::string_view Id)
{
	return ApplyOptions(Id, {}, 0);
}

bool CPlatform::ApplyOptions(std::string_view Id, std::string_view Key, int Value)
{
	auto &P = *m_pImpl;
	if(!P.m_Host.Idle() || Options(Id).empty())
		return false;
	auto &Owner = *P.m_Index.find(Id)->second;
	std::string Saved;
	std::vector<std::pair<SOption *, int>> vChanges;
	bool Found = Key.empty();
	for(auto &Option : Owner.m_vOptions)
	{
		int Next = Option.m_Value;
		if(Key.empty())
			Next = Option.m_Default;
		else if(Option.m_Key == Key)
		{
			if(Value < Option.m_Min || Value > Option.m_Max)
				return false;
			Found = true;
			Next = Value;
		}
		if(Option.m_Value != Next)
			vChanges.emplace_back(&Option, Next);
		Saved += Option.m_Key + "=" + std::to_string(Next) + "\n";
	}
	if(!Found || vChanges.empty())
		return Found;

	// 只允许由宿主菜单提交。一组默认值一次落盘，全部生效后再通知所属实例。
	if(!P.m_Catalog.Write(Id, "tw.options", Saved))
		return false;
	for(const auto &[pOption, Next] : vChanges)
		pOption->m_Value = Next;
	for(const auto &[pOption, Next] : vChanges)
	{
		if(!Owner.m_Active)
			break;
		EmitTo(Id, "options.changed", {TwString(pOption->m_Key.c_str()), TwNumber(Next)});
	}
	return Owner.m_Active;
}

bool CPlatform::Select(std::string_view Slot, std::string_view Id)
{
	if(!m_pImpl->m_Catalog.Select(Slot, Id))
	{
		m_pImpl->Log(m_pImpl->m_Catalog.Error());
		return false;
	}
	m_pImpl->m_Refresh = true;
	return true;
}
bool CPlatform::Permission(std::string_view Id, std::string_view Digest, std::string_view Name, bool Grant)
{
	auto &P = *m_pImpl;
	if(!P.m_Running || Digest.empty() || !P.m_Host.Idle())
		return false;
	// 弹窗打开后脚本可能被替换。只向这次审阅的确切内容授权。
	CCatalog Current(P.m_Root);
	const auto *pMod = Current.Refresh() ? Current.Find(Id) : nullptr;
	if(!pMod || pMod->m_Native || pMod->m_Digest != Digest || !Current.Grant(Id, Name, Grant))
	{
		P.Log("Permission change failed. Reload and check the mod and its requested permissions.");
		return false;
	}
	P.m_Refresh = true;
	return true;
}
bool CPlatform::Retained(std::string_view Id) const { return (m_pImpl->m_Refresh || m_pImpl->m_Faults) && m_pImpl->Retained(Id); }
void CPlatform::EmitNew(const char *pName, std::initializer_list<TwValue> Args, void *pInternal)
{
	m_pImpl->m_Host.Dispatch(pName, Args, pInternal, {}, nullptr, true);
}
bool CPlatform::Register(const char *pName, const char *pSignature, const char *pPermission, const char *pDoc, TwFn Fn, void *pUser)
{
	return Fn && m_pImpl->m_Host.Add(pName, pSignature, pPermission, pDoc, {nullptr, Fn, pUser});
}
void CPlatform::Event(const char *pName, const char *pSignature, const char *pPermission, const char *pDoc)
{
	if(!m_pImpl->m_Host.Add(pName, pSignature, pPermission, pDoc, {}))
		m_pImpl->Log(std::string("invalid event: ") + pName);
}
bool CPlatform::Active(const char *pId) const { return m_pImpl->Active(pId); }
bool CPlatform::Listening(const char *pEvent, std::string_view Id) const { return m_pImpl->m_Host.Listening(pEvent, Id); }
void CPlatform::EmitTo(std::string_view Id, const char *pEvent, std::initializer_list<TwValue> Args, void *pInternal)
{
	if(!Id.empty())
		m_pImpl->m_Host.Dispatch(pEvent, Args, pInternal, Id);
}
bool CPlatform::Selected(const char *pSlot, const char *pEvent) const
{
	const auto Id = m_pImpl->m_Catalog.Selected(pSlot);
	return !Id.empty() && m_pImpl->Active(Id) && (!pEvent || m_pImpl->m_Host.Listening(pEvent, Id));
}
bool CPlatform::Emit(const char *pName, std::initializer_list<TwValue> Args, void *pInternal)
{
	return m_pImpl->m_Host.Dispatch(pName, Args, pInternal, {});
}
bool CPlatform::Replace(const char *pSlot, const char *pEvent, std::initializer_list<TwValue> Args, void *pInternal)
{
	const auto Id = m_pImpl->m_Catalog.Selected(pSlot);
	return !Id.empty() && m_pImpl->m_Host.Dispatch(pEvent, Args, pInternal, Id);
}

void CPlatform::Command(std::string_view Cmd, std::string_view Id)
{
	auto &P = *m_pImpl;
	if(!P.m_Running)
		return;
	if(Cmd == "list")
		P.List();
	else if(Cmd == "reload")
		Reload();
	else if(Cmd == "scan")
		P.m_Refresh = true;
	else if(Cmd == "enable" || Cmd == "disable")
	{
		if(P.m_Catalog.SetEnabled(Id, Cmd == "enable"))
			P.m_Refresh = true;
		else
			P.Log(P.m_Catalog.Error());
	}
	else if(Cmd == "api")
		ExportApi();
}

bool CPlatform::ExportApi()
{
	auto &P = *m_pImpl;
	if(!P.m_Running)
		return false;
	std::string Text = "# TeeWeave API " + std::to_string(TW_ABI_MAJOR) + "." + std::to_string(TW_ABI_MINOR) +
		"\n\nTeeWeave " TW_VERSION " / DDNet " TW_DDNET_VERSION " / " TW_BUILD_ID "\n\n";
	for(const auto &[Name, B] : P.m_Host.Entries())
	{
		if(B.m_Source.m_pOwner && !B.m_Source.m_pOwner->m_Active)
			continue;
		Text += "## `" + Name + "`\n\n";
		Text += B.m_Descriptor.event == 2 ? "Type `" : B.m_Descriptor.event ? "Event `" : "Function `";
		Text += B.m_Signature + "`\n\n" + "    ";
		// 外部说明作为单行代码块输出，不能插入图片、链接或新的标题。
		for(unsigned char C : B.m_Doc)
			Text += C < 32 || C == 127 ? ' ' : static_cast<char>(C);
		Text += "\n\n";
		if(!B.m_Permission.empty())
			Text += "Requires `" + B.m_Permission + "`\n\n";
		if(B.m_Source.m_pOwner)
			Text += "Provider `" + B.m_Source.m_pOwner->m_pMod->m_Id + "`\n\n";
	}
	const bool Success = files::Replace(P.m_Root / "api.md", Text) &&
		files::Replace(P.m_Root / "weave.d.luau", LuauTypes(P.m_Host));
	P.Log(Success ? "Exported TeeWeave/api.md and TeeWeave/weave.d.luau" : "API export failed");
	return Success;
}
}
