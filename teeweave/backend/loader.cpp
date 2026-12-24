#include "loader.h"

#include <base/log.h>
#include <engine/client/graphics_threaded.h>
#include <game/localization.h>

#include <mods/catalog.h>
#include <teeweave/backend.h>
#include <teeweave/build.h>

#include <memory>
#include <utility>
#include <tuple>
#include <type_traits>

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

namespace tw
{
namespace
{
using TModule = std::unique_ptr<std::remove_pointer_t<HMODULE>, decltype(&FreeLibrary)>;

struct SActiveBackend
{
	HMODULE m_Module;
	const TwBackend *m_pFactory;
	IGraphicsBackend *m_pBackend;
	std::string m_Digest;
};

// 客户端仅有一个图形设备。渲染线程不读写此记录，热重载不会改变所有权。
SActiveBackend s_Active{};
const TwBackendHost s_Host = {
	sizeof(TwBackendHost), TW_BUILD_ID, Localize,
	[]() { return CreateGraphicsBackend(Localize); },
	[](IGraphicsBackend *pBackend) { delete pBackend; },
	[](const char *pText) { log_info("teeweave/backend", "%s", pText); }};

bool OpenBackend()
{
	CCatalog Catalog(CCatalog::DefaultRoot());
	if(!Catalog.Refresh())
	{
		log_warn("teeweave", "Cannot read backend selection: %s", Catalog.Error().c_str());
		return false;
	}
	const SMod *pMod = Catalog.Find(Catalog.Selected("backend"));
	if(!pMod)
		return false;
	if(!pMod->m_Native || !pMod->m_Trusted || pMod->m_Build != TW_BUILD_ID ||
		!pMod->m_vRequires.empty() || pMod->m_vReplaces.size() != 1)
	{
		log_warn("teeweave", "Backend %s requires an independent trusted library for build %s", pMod->m_Id.c_str(), TW_BUILD_ID);
		return false;
	}
	TModule Module(static_cast<HMODULE>(Catalog.LoadNative(*pMod)), &FreeLibrary);
	if(!Module)
	{
		log_warn("teeweave", "Backend %s: %s", pMod->m_Id.c_str(), Catalog.Error().c_str());
		return false;
	}
	const auto Query = reinterpret_cast<TwBackendQuery>(GetProcAddress(Module.get(), "TeeWeaveBackend"));
	try
	{
		const auto *pFactory = Query ? Query(TW_BUILD_ID) : nullptr;
		if(!pFactory || pFactory->size < sizeof(TwBackend) || !pFactory->id || !pFactory->build ||
			pMod->m_Id != pFactory->id || pMod->m_Build != pFactory->build || !pFactory->create || !pFactory->destroy)
		{
			log_warn("teeweave", "Backend %s returned an incompatible factory", pMod->m_Id.c_str());
			return false;
		}
		if(auto *pObject = pFactory->create(&s_Host))
		{
			s_Active = {Module.release(), pFactory, pObject, pMod->m_Digest};
			return true;
		}
	}
	catch(...)
	{
		// 异常对象必须在 DLL 仍然有效时析构。
	}
	log_warn("teeweave", "Backend %s failed to create, using default backend", pMod->m_Id.c_str());
	return false;
}
}

bool ActiveBackend(std::string_view Id, std::string_view Digest)
{
	return s_Active.m_pFactory && Id == s_Active.m_pFactory->id && Digest == s_Active.m_Digest;
}

bool TryBackend(IGraphicsBackend *&pBackend, const std::function<int()> &Init)
{
	if(s_Active.m_Module || !OpenBackend())
		return false;
	pBackend = s_Active.m_pBackend;
	auto Display = std::tie(g_Config.m_GfxScreen, g_Config.m_GfxScreenWidth, g_Config.m_GfxScreenHeight,
		g_Config.m_GfxScreenRefreshRate, g_Config.m_GfxFsaaSamples);
	const std::tuple<int, int, int, int, int> Saved = Display;
	try
	{
		if(Init() == 0)
		{
			log_info("teeweave", "Using external backend %s", s_Active.m_pFactory->id);
			return true;
		}
	}
	catch(...)
	{
		// 先离开异常处理，再释放含异常类型和析构函数的模块。
	}
	log_warn("teeweave", "Backend %s failed to initialize, using default backend", s_Active.m_pFactory->id);
	ReleaseBackend(pBackend);
	pBackend = nullptr;
	Display = Saved;
	return false;
}

bool ReleaseBackend(IGraphicsBackend *pBackend)
{
	if(!pBackend || pBackend != s_Active.m_pBackend)
		return false;
	const auto Active = std::move(s_Active);
	s_Active = {};
	try
	{
		// 先排空后台任务及 GPU 队列，再在分配对象的模块中销毁，最后释放 DLL。
		pBackend->Shutdown();
		Active.m_pFactory->destroy(pBackend);
	}
	catch(...)
	{
		// 违约的后端可能仍有线程执行，不能卸载代码。
		log_error("teeweave", "Backend failed to shut down, keeping module resident");
		return true;
	}
	log_info("teeweave", "Released external backend %s", Active.m_pFactory->id);
	FreeLibrary(Active.m_Module);
	return true;
}
}
