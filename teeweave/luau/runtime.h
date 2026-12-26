#ifndef TEEWEAVE_LUAU_RUNTIME_H
#define TEEWEAVE_LUAU_RUNTIME_H

#include <teeweave/sdk.h>

// 内置运行时也只依赖公开注册表。每个脚本的实例由宿主单独创建和释放。
// 宿主诊断只读统计，限定由内置 Luau 创建的活动实例，不向插件暴露其他运行时的对象。
size_t TwLuauHeap(const void *pState, TwUnload Destroy);
extern "C" int TwLuauLoad(const TwApi *pApi, void **ppState);

#endif
