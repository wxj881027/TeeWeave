# 从零编译一个 C++ 插件

这一课用一个很小的原生服务演示整条开发流程。DLL 计算二维向量的长度，Luau 消费者传入 3 和 4，拿到 5。这样即使不进地图，也能分清是哪一步出了问题。

向量长度本来就可以用 Luau 算。选这个例子是为了方便核对。实际项目中，可以把大量碰撞采样、几何处理或可复用算法移到原生层，让脚本继续决定显示方式。

## 1. 准备目录和工具

使用 Windows x64、Visual Studio 2022 的「使用 C++ 的桌面开发」工作负载或相应 Build Tools，安装 MSVC x64 工具、Windows SDK、CMake 3.24 或更高版本和 Ninja。使用客户端便携包里的 `SDK`，便于直接测试。

1. 退出正在使用该测试目录的客户端。给实验使用一份干净的体验包。
2. 在资源管理器打开 `SDK`，确认能看到 `cmake-windows.cmd` 和 `include/teeweave/sdk.hpp`。
3. 在地址栏输入 `cmd` 并回车。以下命令都在这个 CMD 里运行，保持当前目录为 `SDK`。
4. 执行 `cmake-windows.cmd --version`，检查包装脚本能找到工具链。若窗口只显示错误，先在 Visual Studio Installer 确认 x64 组件。
5. 新建 `lesson-native` 文件夹。用编辑器创建下面三个文件，注意不要多出 `.txt`。

```text
SDK/
  cmake-windows.cmd
  include/teeweave/
    sdk.h
    sdk.hpp
  lesson-native/
    CMakeLists.txt
    plugin.cpp
    manifest.ini
```

## 2. 写清单

保存为 `lesson-native/manifest.ini`。文件名 `LessonMath.dll` 必须和构建结果一致。默认禁用，等玩家核对再打开。

<!-- sample:manifest.ini -->
```ini
[mod]
id=lesson.math
name=Lesson Math
category=开发示例
description=向使用方提供计算二维向量长度的原生服务。
usage=仅在核对 DLL 后信任并启用。搭配原生服务测试脚本使用。
version=1.0
library=LessonMath.dll
default=0
```

这里的 `version` 是插件自己的版本。示例只使用公共 SDK，无需填客户端构建标识。

## 3. 写 C++ 入口和服务

保存为 `lesson-native/plugin.cpp`。

<!-- sample:plugin.cpp -->
```cpp
#include <teeweave/sdk.hpp>

#include <cmath>

namespace
{
class CLessonMath
{
    teeweave::Host m_Host;

    static TwValue Length(void *, const TwCall *pCall)
    {
        const double X = pCall->args[0].number;
        const double Y = pCall->args[1].number;
        const double Result = std::hypot(X, Y);
        if(!std::isfinite(Result))
            return TwError("vector length out of range");
        return TwNumber(Result);
    }

public:
    explicit CLessonMath(teeweave::Host Host) : m_Host(Host) {}

    bool Load()
    {
        return m_Host.Provide("lesson.math.length", "number,number->number",
            "Length of a 2D vector.", Length, this);
    }
};
}

extern "C" TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t Major, uint32_t)
{
    return teeweave::Plugin<CLessonMath>(Major, "lesson.math");
}
```

按宿主找到插件的顺序阅读这段代码。

1. Windows 加载 DLL 后，宿主查找导出的 `TeeWeavePlugin`。`extern "C"` 固定 C 链接，`TW_EXPORT` 导出符号。
2. `teeweave::Plugin<CLessonMath>` 提供插件描述符、创建和销毁入口。ABI 大版本不匹配时拒绝加载。末尾的字符串必须与清单 ID 一致。
3. 构造函数收到 `teeweave::Host`，它封装宿主函数表。`Load()` 负责注册本插件提供的能力。返回 `false` 表示初始化失败。
4. 注册的服务名 `lesson.math.length` 以插件 ID 为前缀。`number,number->number` 的两个参数和一个返回值由注册表校验。
5. 脚本调用服务时，`TwCall` 带来参数。C++ 数组从 0 开始，所以第二项是 `args[1]`。用 `TwNumber` 返回数字，无法处理时用 `TwError` 报告。

## 4. 写构建文件

保存为 `lesson-native/CMakeLists.txt`。只包含 SDK 头文件，无需把 DDNet 编到 DLL 里。

<!-- sample:CMakeLists.txt -->
```cmake
cmake_minimum_required(VERSION 3.24)
project(LessonMath LANGUAGES CXX)
add_library(LessonMath SHARED plugin.cpp)
target_compile_features(LessonMath PRIVATE cxx_std_17)
target_compile_options(LessonMath PRIVATE /utf-8 /W4 /EHsc)
target_include_directories(LessonMath PRIVATE "../include")
set_target_properties(LessonMath PROPERTIES
    MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
```

在 `SDK` 目录的 CMD 里顺序执行下面两条命令。第一条生成构建目录，第二条编译和链接。

```bat
cmake-windows.cmd -S lesson-native -B out-lesson -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake-windows.cmd --build out-lesson --target LessonMath
```

找到 `out-lesson\LessonMath.dll`。不需要把 `.obj`、`.lib`、`.exp` 或整个构建目录交给玩家。

## 5. 安装自己刚编译的 DLL

下面使用便携包里 `SDK` 的相对路径。若只解压了独立 SDK 压缩包，请将文件手动放到测试客户端旁的同名目录。首次安装先确认目标文件夹为空。

```bat
mkdir ..\TeeWeave\mods\lesson-math
copy lesson-native\manifest.ini ..\TeeWeave\mods\lesson-math\
copy out-lesson\LessonMath.dll ..\TeeWeave\mods\lesson-math\
..\twctl.exe info lesson.math
```

核对清单、路径、摘要。原生 DLL 具有当前游戏进程能使用的系统权限。只对来源可核验、你愿意执行的文件继续操作。**不要给陌生 DLL 批量授权。**

```bat
..\twctl.exe trust lesson.math
..\twctl.exe enable lesson.math
```

第一条会要求输入大写 `TRUST`。摘要用于识别文件内容。换了 DLL，需要再次核对和信任。启用是另一个动作。

## 6. 写 Luau 消费者

把下面文件存到客户端的 `TeeWeave/mods/use_math.luau`，它和 `lesson-math` 文件夹平级。

<!-- sample:use_math.luau -->
```luau
-- id=lesson.consumer
-- requires=lesson.math
-- name=原生服务测试
-- category=开发示例
-- description=用 3 和 4 调用原生向量长度服务。
-- usage=需要启用 Lesson Math。在 F1 里检查 LessonMath 5。

local answer = weave.lesson.math.length(3, 4)
assert(answer == 5, "长度服务应返回 5")
print("LessonMath", answer)

weave.on("hud.draw", function(w, h)
    local p = weave.game.player(weave.game.local_id())
    if p[8] ~= 1 then return end
    local speed = weave.lesson.math.length(p[3], p[4])
    weave.draw.text(12, 160, 10, string.format("原生速度 %.1f", speed), 0xFFD580FF)
end)
```

打开测试客户端，按 F1。找到 `[lesson.consumer] LessonMath 5`。执行 `tw_list` 确认两个 ID 都是 `active`。执行 `tw_api`，在 `TeeWeave/api.md` 和 `TeeWeave/weave.d.luau` 里搜索 `lesson.math.length`。进图后左边还会多一行原生计算的速度。

服务只注册了一次。运行时从公共描述符生成脚本绑定。你无需替 Luau 再手写一份相同的数学函数。

## 7. 修改、验证、卸载

- 将测试输入改成 `(5, 12)`，断言改为 13，保存后执行 `tw_scan`。只有消费脚本变动时，无需重新编译 DLL。
- 只关闭 `lesson.math`，检查消费者的依赖错误。再启用，消费者应一起恢复。
- 修改 C++ 后先关闭该测试客户端，重新构建，再替换 DLL。Windows 可能锁定正在加载的文件。重新检查摘要、信任和状态。
- 不再使用时退出测试客户端，运行 `..\twctl.exe revoke lesson.math`，再将消费脚本和插件目录移出 mods。
- 独立发布时交付 `lesson-math/manifest.ini`、`lesson-math/LessonMath.dll` 以及可选的 `use_math.luau`。写清 ABI、用途、已知限制和验证过的环境。不要包含你自己的策略文件。

## 8. 下一步看 SDK 的两个项目

| 目录 | 重点 | 建议练习 |
| --- | --- | --- |
| `SDK/native-example` | 对象句柄、`counter.changed` 事件和生命周期 | 运行 `use_counter.luau`，在一次会话重置后观察计数，再给计数器加一个读取服务 |
| `SDK/map-example` | `replaces=map`、地图分块、可见范围和缓存 | 改一个配色，切换原版与自定义渲染器，记录放大缩小时的绘制开销 |

公共 ABI 和 C++ 封装属于同一份 SDK。不要在 DLL 边界传递标准库容器、异常、跨模块释放的裸对象或临时字符串地址。回调参数只在调用期有效，返回的文本和数字数组要在下一次宿主调用前复制。对象工厂使用句柄和释放函数，卸载时停止自己创建的工作线程。

访问内部对象或替换后端时另读 [渲染与底层扩展](rendering.md)。这类插件对构建标识、头文件和资源所有权有额外要求。
