#ifndef TEEWEAVE_BACKEND_H
#define TEEWEAVE_BACKEND_H

#include <stdint.h>

class IGraphicsBackend;

// 高级原生接口，必须使用同一客户端构建的 IGraphicsBackend 和 CCommandBuffer。
// 只供图形初始化阶段使用，不属于 SDK 的跨构建 ABI 承诺。
#pragma pack(push, 8)
struct TwBackendHost
{
	uint32_t size;
	const char *build;
	const char *(*translate)(const char *, const char *);
	IGraphicsBackend *(*createDefault)();
	void (*destroyDefault)(IGraphicsBackend *);
	void (*log)(const char *);
};
struct TwBackend
{
	uint32_t size;
	const char *id;
	const char *build;
	IGraphicsBackend *(*create)(const TwBackendHost *);
	void (*destroy)(IGraphicsBackend *);
};
#pragma pack(pop)

using TwBackendQuery = const TwBackend *(*)(const char *);
#ifdef TW_BACKEND_BUILD
extern "C" __declspec(dllexport) const TwBackend *TeeWeaveBackend(const char *pBuild);
#endif

#endif
