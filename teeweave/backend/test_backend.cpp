#define TW_BACKEND_BUILD
#include <teeweave/backend.h>
#include <teeweave/build.h>

#include "forwarding.h"

#include <cstdio>
#include <cstring>
#include <new>
#include <windows.h>

namespace
{
// 仅供工作区集成测试。转发真正的 GPU 工作，在提交前统计命令，释放前报告计数。
class CProbe final : public tw::CForwardingBackend
{
	const TwBackendHost &m_Host;
	uint64_t m_Submits = 0;
	uint64_t m_Commands = 0;
	const bool m_Capture;

public:
	CProbe(const TwBackendHost &Host, IGraphicsBackend &Backend) :
		CForwardingBackend(Backend),
		m_Host(Host),
		m_Capture(GetEnvironmentVariableA("TW_TEST_WINDOW_FOCUSED", nullptr, 0) != 0)
	{
	}

	~CProbe() override
	{
		char aMessage[128];
		std::snprintf(aMessage, sizeof(aMessage), "TW_BACKEND_PROBE %llu submits %llu commands",
			static_cast<unsigned long long>(m_Submits), static_cast<unsigned long long>(m_Commands));
		m_Host.log(aMessage);
		m_Host.destroyDefault(&m_Backend);
	}

	int WindowActive() override
	{
		// 私有测试桌面没有输入焦点。仅在截图用例中让 DDNet 自带的截图命令接受这一帧。
		return m_Capture ? 1 : m_Backend.WindowActive();
	}

	void RunBuffer(CCommandBuffer *pBuffer) override
	{
		++m_Submits;
		for(const auto *pCmd = pBuffer->Head(); pCmd; pCmd = pCmd->m_pNext)
			++m_Commands;
		m_Backend.RunBuffer(pBuffer);
	}
};

IGraphicsBackend *Create(const TwBackendHost *pHost)
{
	if(!pHost || pHost->size < sizeof(TwBackendHost) || !pHost->createDefault || !pHost->destroyDefault || !pHost->log)
		return nullptr;
	if(GetEnvironmentVariableA("TW_TEST_BACKEND_FAIL", nullptr, 0))
		return nullptr;
	auto *pBackend = pHost->createDefault();
	if(!pBackend)
		return nullptr;
	auto *pProbe = new(std::nothrow) CProbe(*pHost, *pBackend);
	if(!pProbe)
		pHost->destroyDefault(pBackend);
	return pProbe;
}

const TwBackend s_Backend{sizeof(TwBackend), "test.backend", TW_BUILD_ID, Create,
	[](IGraphicsBackend *pBackend) { delete pBackend; }};
}

extern "C" __declspec(dllexport) const TwBackend *TeeWeaveBackend(const char *pBuild)
{
	return pBuild && std::strcmp(pBuild, TW_BUILD_ID) == 0 ? &s_Backend : nullptr;
}
