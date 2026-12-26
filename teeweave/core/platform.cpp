#include "platform.h"
#include "api_docs.h"
#include "bindings.h"
#include "registry.h"
#include <luau/runtime.h>
#include <mods/files.h>
#include <teeweave/build.h>

#include <algorithm>
#include <charconv>
#include <cstdio>

namespace tw
{
namespace
{
bool Backend(const SMod &Mod)
{
	return std::find(Mod.m_vReplaces.begin(), Mod.m_vReplaces.end(), "backend") != Mod.m_vReplaces.end();
}

using TChanges = std::vector<std::pair<SOption *, int>>;
using TData = std::map<std::string, std::string, std::less<>>;

std::string PackOptions(SInstance &Owner, const TChanges &vChanges)
{
	std::string Saved;
	auto Change = vChanges.begin();
	// 两个调用方都按声明顺序产生变更。写入成功前实例仍然持有原值。
	for(auto &Option : Owner.m_vOptions)
	{
		int Next = Option.m_Value;
		if(Change != vChanges.end() && Change->first == &Option)
		{
			Next = Change->second;
			++Change;
		}
		Saved += Option.m_Key + "=" + std::to_string(Next) + "\n";
	}
	return Saved;
}

bool Publish(CPlatform &Host, SInstance &Owner, const TChanges &vChanges)
{
	for(const auto &[pOption, Next] : vChanges)
		pOption->m_Value = Next;
	for(const auto &[pOption, Next] : vChanges)
	{
		if(!Owner.m_Active)
			break;
		Host.EmitTo(Owner.Id(), "options.changed", {TwString(pOption->m_Key.c_str()), TwNumber(Next)});
	}
	return Owner.m_Active;
}

struct SImport
{
	TChanges m_vOptions;
	TData m_Private;
	std::string m_Bindings;
};

SImport ImportPlan(SInstance &Owner, const TData &Source, const TData &Current, std::string_view FromId)
{
	SImport Plan;
	const SMod::TImportKeys *pKeys = nullptr;
	if(FromId != Owner.Id())
	{
		const auto Mapping = Owner.m_pMod->m_Imports.find(FromId);
		if(Mapping == Owner.m_pMod->m_Imports.end())
			return {};
		pKeys = &Mapping->second;
	}
	else
	{
		for(const auto &[Key, Value] : Source)
		{
			if(Current.contains(Key))
				continue;
			if(Key == "tw.bindings")
				Plan.m_Bindings = CBindingMap::Compatible(Value, Owner.m_pMod->m_vActions);
			else if(!Key.starts_with("tw."))
				Plan.m_Private.emplace(Key, Value);
		}
	}
	const auto It = Source.find("tw.options");
	if(It == Source.end())
		return Plan;
	// 老版本存储仅含 key 和整数值。忽略不再声明、超界或尚未获得对应能力的选项。
	std::map<std::string_view, int> Values;
	std::string_view Remaining = It->second;
	while(!Remaining.empty())
	{
		const auto Newline = Remaining.find('\n');
		const auto Line = Remaining.substr(0, Newline);
		Remaining.remove_prefix(Newline == Remaining.npos ? Remaining.size() : Newline + 1);
		const auto Separator = Line.find('=');
		if(Separator == Line.npos || !Separator || Separator > 48)
			continue;
		int Value = 0;
		const auto *pEnd = Line.data() + Line.size();
		const auto Parsed = std::from_chars(Line.data() + Separator + 1, pEnd, Value);
		if(Parsed.ec == std::errc{} && Parsed.ptr == pEnd)
			Values.emplace(Line.substr(0, Separator), Value);
	}
	for(auto &Option : Owner.m_vOptions)
	{
		std::string_view SourceKey = Option.m_Key;
		if(pKeys)
		{
			const auto Key = pKeys->find(Option.m_Key);
			if(Key == pKeys->end())
				continue;
			SourceKey = Key->second;
		}
		const auto Value = Values.find(SourceKey);
		if(Value != Values.end() && Value->second >= Option.m_Min && Value->second <= Option.m_Max &&
			Value->second != Option.m_Value && Option.Available(*Owner.m_pMod))
			Plan.m_vOptions.emplace_back(&Option, Value->second);
	}
	return Plan;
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
	uint64_t m_Generation = 0;
	std::string m_StorageReload;
	const CCatalog *m_pRefreshing = nullptr;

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
		m_StorageReload.clear();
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
		++m_Generation;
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
		++m_Generation;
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
				(pNew && pNew->m_Id != m_StorageReload && *pNew == *p->m_pMod && std::all_of(vRequires.begin(), vRequires.end(),
					[this](const auto &Id) { return Retained(Id); })));
		}
		const auto Map = m_Catalog.Selected("map");
		m_pRefreshing = &Next;
		if(m_pfnBefore)
			m_pfnBefore(m_pUser, Map != Next.Selected("map") || !Retained(Map));
		m_pRefreshing = nullptr;
		m_StorageReload.clear();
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
	m_pImpl->m_Host.NextFrame();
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
void CPlatform::Profile(bool Enabled) { m_pImpl->m_Host.Profile(Enabled); }
void CPlatform::DrawBudget(unsigned Microseconds) { m_pImpl->m_Host.DrawBudget(Microseconds); }
SModMetrics CPlatform::Metrics(std::string_view Id) const { return m_pImpl->m_Host.Metrics(Id); }
const CCatalog &CPlatform::Catalog() const { return m_pImpl->m_Catalog; }
uint64_t CPlatform::Generation() const { return m_pImpl->m_Generation; }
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
	if(!P.m_Host.Idle() || P.m_StorageReload == Id || Options(Id).empty())
		return false;
	auto &Owner = *P.m_Index.find(Id)->second;
	TChanges vChanges;
	bool Found = Key.empty();
	for(auto &Option : Owner.m_vOptions)
	{
		int Next = Option.m_Value;
		if(Key.empty())
			Next = Option.m_Default;
		else if(Option.m_Key == Key)
		{
			if(Value < Option.m_Min || Value > Option.m_Max || !Option.Available(*Owner.m_pMod))
				return false;
			Found = true;
			Next = Value;
		}
		if(Option.m_Value != Next)
			vChanges.emplace_back(&Option, Next);
	}
	if(!Found || vChanges.empty())
		return Found;

	// 只允许由宿主菜单提交。一组默认值一次落盘，全部生效后再通知所属实例。
	if(!P.m_Catalog.Write(Id, "tw.options", PackOptions(Owner, vChanges)))
		return false;
	return Publish(*this, Owner, vChanges);
}

bool CPlatform::ReadSetting(std::string_view Id, std::string_view Key, std::string &Value) const
{
	return m_pImpl->m_Catalog.Read(Id, Key, Value);
}

bool CPlatform::WriteBindings(std::string_view Id, std::string_view Value)
{
	auto &P = *m_pImpl;
	return P.m_Host.Idle() && P.Active(Id) && P.m_Catalog.Write(Id, "tw.bindings", Value);
}

std::vector<SMigration> CPlatform::Migrations(std::string_view Id) const
{
	auto &P = *m_pImpl;
	std::vector<SMigration> vSources;
	if(!P.m_Host.Idle() || P.m_Refresh || P.m_Reload || !P.Active(Id))
		return {};
	auto &Owner = *P.m_Index.find(Id)->second;
	CCatalog Current(P.m_Root);
	const auto *pMod = Current.Refresh() ? Current.Find(Id) : nullptr;
	TData Destination;
	if(!pMod || *pMod != *Owner.m_pMod || !Current.LoadStorage(Id, {}, Destination))
		return {};
	for(const auto &[FromId, Digest] : Current.History(Id))
	{
		TData Source;
		if(!Current.LoadStorage(Id, Digest, Source, FromId))
			continue;
		const auto Plan = ImportPlan(Owner, Source, Destination, FromId);
		if(!Plan.m_vOptions.empty() || !Plan.m_Private.empty() || !Plan.m_Bindings.empty())
			vSources.push_back({Digest, Plan.m_vOptions.size(), Plan.m_Private.size(), !Plan.m_Bindings.empty(), FromId});
	}
	return vSources;
}

bool CPlatform::Migrate(std::string_view Id, std::string_view Digest, std::string_view FromDigest, bool Options, bool Private, bool Bindings,
	std::string_view FromId)
{
	auto &P = *m_pImpl;
	if(FromId.empty())
		FromId = Id;
	const bool Merged = FromId != Id;
	if(!P.m_Host.Idle() || P.m_Refresh || P.m_Reload || !P.Active(Id) || FromDigest.empty() ||
		(!Options && !Private && !Bindings))
		return false;
	if(Merged ? Private || Bindings : FromDigest == Digest)
		return false;
	auto &Owner = *P.m_Index.find(Id)->second;
	CCatalog Current(P.m_Root);
	const auto *pMod = Current.Refresh() ? Current.Find(Id) : nullptr;
	if(!pMod || pMod->m_Digest != Digest || *pMod != *Owner.m_pMod)
		return false;
	if(Merged)
	{
		// 拒绝未声明、已被清理或已不在历史候选中的跨 ID 来源。
		if(!pMod->m_Imports.contains(FromId))
			return false;
		const auto vSources = Current.History(Id);
		const auto Match = [&](const auto &Source) { return Source.first == FromId && Source.second == FromDigest; };
		if(std::none_of(vSources.begin(), vSources.end(), Match))
			return false;
	}
	TData Source, Destination;
	if(!Current.LoadStorage(Id, FromDigest, Source, FromId) || !Current.LoadStorage(Id, Digest, Destination))
		return false;
	const auto Plan = ImportPlan(Owner, Source, Destination, FromId);
	if((Options && Plan.m_vOptions.empty()) || (Private && Plan.m_Private.empty()) || (Bindings && Plan.m_Bindings.empty()))
		return false;
	if(Options)
		Destination["tw.options"] = PackOptions(Owner, Plan.m_vOptions);
	if(Private)
		Destination.insert(Plan.m_Private.begin(), Plan.m_Private.end());
	if(Bindings)
		Destination["tw.bindings"] = Plan.m_Bindings;
	// 一次替换目标文件，不改动来源。隐私数据只补空缺键，不能连带导入策略。
	if(!Current.StoreStorage(Id, Destination))
		return false;
	if(Private)
	{
		// 旧回调仍可能持有迁移前的私有缓存，不能让它在重建前把缓存写回新文件。
		// 新实例加载时一起取得刚导入的选项和私有值，使用者跟随依赖顺序重建。
		P.m_StorageReload = Id;
		P.m_Refresh = true;
		return true;
	}
	if(Bindings)
		P.m_Refresh = true;
	return !Options || Publish(*this, Owner, Plan.m_vOptions);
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
	const auto *pMod = m_pImpl->m_Catalog.Find(Id);
	if(!pMod || std::find(pMod->m_vPermissions.begin(), pMod->m_vPermissions.end(), Name) == pMod->m_vPermissions.end())
		return false;
	std::vector<std::string> vGranted;
	for(const auto &Permission : pMod->m_vPermissions)
		if(Permission == Name ? Grant : pMod->Allows(Permission))
			vGranted.push_back(Permission);
	return Review(Id, Digest, vGranted, false);
}

bool CPlatform::Review(std::string_view Id, std::string_view Digest, const std::vector<std::string> &vGranted, bool Enable)
{
	auto &P = *m_pImpl;
	if(!P.m_Running || P.m_Refresh || P.m_Reload || !P.m_Host.Idle())
		return false;
	if(!P.m_Catalog.Review(Id, Digest, vGranted, Enable))
	{
		P.Log("Permission change failed: " + P.m_Catalog.Error());
		return false;
	}
	P.m_Refresh = true;
	return true;
}

bool CPlatform::ReviewNative(std::string_view Id, std::string_view Digest, bool Trust)
{
	auto &P = *m_pImpl;
	if(!P.m_Running || P.m_Refresh || P.m_Reload || !P.m_Host.Idle())
		return false;
	if(!P.m_Catalog.ReviewNative(Id, Digest, Trust))
	{
		P.Log("DLL trust change failed: " + P.m_Catalog.Error());
		return false;
	}
	P.m_Refresh = true;
	return true;
}

bool CPlatform::RefreshingPermissions(std::string_view Id) const
{
	const auto &P = *m_pImpl;
	if(!P.m_pRefreshing || P.m_StorageReload == Id || !P.Active(Id))
		return false;
	const auto *pNext = P.m_pRefreshing->Find(Id);
	const auto &Current = *P.m_Index.find(Id)->second->m_pMod;
	// 仅同一脚本内容的可选权限调整可以借用宿主状态，停用、失效、换包和依赖重建都不可继承。
	return pNext && !pNext->m_Native && pNext->m_Error.empty() && pNext->m_Digest == Current.m_Digest &&
		pNext->m_Path == Current.m_Path && std::all_of(Current.m_vRequires.begin(), Current.m_vRequires.end(),
			[&](const auto &Provider) { return P.Retained(Provider); }) &&
		std::any_of(Current.m_vPermissions.begin(), Current.m_vPermissions.end(),
			[&](const auto &Name) { return !Current.Required(Name) && pNext->Allows(Name) != Current.Allows(Name); });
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
