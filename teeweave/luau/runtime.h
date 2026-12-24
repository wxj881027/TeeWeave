#ifndef TEEWEAVE_LUAU_RUNTIME_H
#define TEEWEAVE_LUAU_RUNTIME_H

#include <teeweave/sdk.h>

// 内置运行时也只依赖公开注册表。每个脚本的实例由宿主单独创建和释放。
extern "C" int TwLuauLoad(const TwApi *pApi, void **ppState);

#endif
