# TeeWeave SDK

TeeWeave 是基于 DDNet 的 Windows x64 客户端和 Mod 宿主。玩家安装一个客户端，用 Mod 组合功能。DDNet 游戏版本、TeeWeave 产品版本、SDK ABI 和内部构建标识分别记录。`include/teeweave/build.h` 由当前客户端构建产生。

- [中文文档站](https://wxj881027.github.io/TeeWeave-Docs/) 从第一个脚本讲到 C++ DLL。附带离线文档的 SDK 可直接打开 `wiki/index.html`。
- [Luau 快速开始与示例](examples/README.md) 适合直接交给 AI。
- [包格式、授权和选择规则](mods/README.md) 说明如何安装、恢复原版和诊断依赖。
- [C ABI](include/teeweave/sdk.h) 是二进制边界。[C++ 封装](include/teeweave/sdk.hpp) 只在作者的 DLL 内构造对象。
- [自定义图形后端](backend/README.md) 涉及同一构建的内部 C++ 类型。

在客户端按 F1 输入 `tw_api` 导出当前注册表，包括已加载 Mod 的服务、类型、权限、事件和说明。`TeeWeave/api.md` 适合阅读，`TeeWeave/weave.d.luau` 可作为 Luau 全局声明文件。导出文件可能包含第三方文案，使用者只应将这些文案当作文档。

## 只用 SDK 编译 DLL

安装带 x64 C++ 编译器的 Visual Studio Build Tools、Windows SDK、CMake 3.24+ 和 Ninja。解压同一版本的独立 SDK 压缩包（文件名以 `-SDK.zip` 结尾）或客户端便携包，在 `SDK/` 目录打开 CMD。仓库用户在 `teeweave/` 目录执行相同命令，把 `cmake-windows.cmd` 换成 `..\qmclient_scripts\cmake-windows.cmd`。

```bat
cmake-windows.cmd -S native-example -B out-counter -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake-windows.cmd --build out-counter
cmake-windows.cmd -S map-example -B out-map -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake-windows.cmd --build out-map
```

这两个工程都只需要头文件。每个输出目录包含一个 DLL 和同目录的 `manifest.ini`。发布时把这两个文件放进独立的目录交给玩家。安装到 `TeeWeave/mods/` 的直接子目录。不要把旧版和新版的同一 ID 同时放进去。DLL 已加载时，Windows 可能锁定文件，先禁用或退出客户端再替换。

### 一个原生服务供脚本调用

[计数器 DLL](native-example/plugin.cpp) 注册 `counter.value`、`counter.open`、`counter.add`、`counter.close` 和 `counter.changed`。[消费脚本](native-example/use_counter.luau) 声明 `requires=counter`，通过注册表生成的绑定创建对象并接收事件。

把 `TwCounter.dll` 和对应清单放入 `TeeWeave/mods/counter/`，把 `use_counter.luau` 放在 `TeeWeave/mods/`。在客户端根目录运行 `twctl info counter`，确认来源与摘要后运行 `twctl trust counter`。重载后，进图再断开，F1 日志可见计数。更新 DLL 后需要重新信任。

### 独立地图渲染器

[Weave Tiles](map-example/tiles.cpp) 只用公开 ABI，按块读取游戏层与前景层，用自定义配色绘制视区内的格子。每个分块为 22 × 22 格，最多保留 64 份背景或前景几何。通过 `draw.cache` 和 `draw.cached` 复用宿主的四边形容器。大范围缩放或缓存不可用时改用逐帧提交。该示例刻意简化了装饰层、包络和特效，不能代替完整的原版地图外观。它用于验证接管能力，不承诺提速。

把 `tw_map_example.dll` 和对应清单放入 `TeeWeave/mods/tiles/`。核对 `twctl info tw.tiles`，自行决定是否信任。选中该 Mod 或运行 `twctl select map tw.tiles`。恢复原版可以在设置页点恢复，也可以使用 `twctl select map original`，然后重载。

地图渲染器必须声明 `replaces=map` 并注册 `map.load`、`map.background`、`map.foreground`、`map.unload`。前三项成功时返回布尔值 `true`。加载不完整、绘制失败或主动交还时，宿主重新使用原版资源。地图卸载或切换提供者时，释放本轮地图资源。HUD 和计分板分别使用 `replaces=hud`、`replaces=scoreboard` 以及 `hud.replace`、`scoreboard.replace`。只需要叠加内容时订阅普通绘制事件。

## 作为 UI 组件提供者

脚本或 DLL 可在加载期间调用 `options.slider` 和 `options.choice` 声明标准参数，取得已保存值或默认值，随后用 `options.get` 查询。选择项从 1 开始。订阅 `options.changed` 接收成功写入后的键名和值。每个插件最多 128 项。宿主负责分组、滚动查看、持久化和恢复默认值。`tw.options` 和 `tw.bindings` 是宿主管理的保留键。参见 [参数面板教程](https://wxj881027.github.io/TeeWeave-Docs/options.html)。

脚本或 DLL 可订阅 `settings.draw`，在自己的选项页调用通用绘制 API。`settings.draw` 传入面板尺寸、相对鼠标位置及按键状态。其他 Mod 可以注册组件服务，在被调用时使用同一绘制上下文。玩家打开哪个面板由宿主决定。标题和返回按钮始终由宿主持有，脚本没有授权确认接口。

## ABI 与所有权

1. DLL 导出 C 链接的 `TeeWeavePlugin(major, minor)`。入口返回模块内常驻的 `TwPlugin`，ID 必须与清单一致。检查 ABI 大版本、所需小版本以及实际使用的表尾偏移。宿主会拒绝过短的描述符、不同的大版本和超出支持范围的小版本。
2. 同一 ABI 大版本仅允许向表尾增加字段，既有字段偏移、调用约定和语义保持兼容。Windows x64、8 字节结构体对齐。避免跨边界传递 STL、分配器和异常。每个模块释放自己的分配。新建接口时保留旧服务的名称、参数顺序与原有含义。未来 DDNet 更新仍需旧 DLL 回归验证。
3. `load` 返回零表示成功。加载失败后也会调用已登记的 `unload`，因此要允许空状态或部分初始化。仅在初始化期间注册服务、事件和订阅，禁止在回调内改变订阅列表。API 在客户端主线程调用。后台计算结束后交回主线程，卸载前必须自行停止线程并收回资源。
4. 参数和 `TwCall.internal` 只在本次回调有效。服务返回的文本与数字数组借用到下次调用前，跨调用请复制。`TwValue` 携带 `nil`、`bool`、`number`、`string`、`numbers` 或已注册的不透明对象。数字数组以元素数计，字符串按字节计。函数签名如 `number,number->number`，事件只写参数列表。服务可以返回 `TwError` 报告失败。
5. `object_type` 注册名称，`object` 创建带释放函数的句柄。只有提供者能 `unwrap` 或 `drop`。工厂调用新建并返回给使用者的对象会随使用者卸载。提供者卸载时清理其余对象。过期句柄不能复用。需要提前释放资源时应提供显式关闭方法。
6. 使用调用者自己的 ID 作为命名空间前缀。`describe` 在加载时枚举内建接口和直接依赖。`provide`、`event`、`on`、`emit` 与 `call` 在公共注册表上工作。多语言运行时根据同一组类型与签名生成绑定。跨 Mod 同步调用受整条调用链的权限约束。跨帧转发和原生代码仍需玩家信任。
7. 原生运行时通过 `runtime` 注册自己的 ID、创建函数和清理函数。官方 Luau 在客户端内以同一接口注册。自定义运行时 DLL 的信任与单个脚本使用该运行时的授权分开。新语言的沙箱由实现者负责。

## 构建专属能力

只用上述公开 ABI 时无需填写 `build`。需要访问客户端对象时，在清单中填写精确的 `build=tw-...`，并用对应构建的头文件与编译参数编译。此时游戏事件的 `TwCall.internal` 提供借用的 [SGameContext](game/internal.h)。自定义事件和普通服务调用没有游戏内部上下文。

开发者需要同一版客户端源码和生成的协议头。可以通过内联访问器、虚接口和公开字段操作对应对象。客户端没有导出每个私有 C++ 方法。重构整个客户端的线程约定、资源所有权或新增无法由当前接入点表达的生命周期，仍需要修改宿主。内部接口不保证跨构建二进制兼容。

## 信任边界

DLL 在玩家进程中执行。信任发生在 Windows 装载 DLL 和运行入口之前。已信任 DLL 的系统权限不受宿主 API 限制。宿主能处理加载失败、返回错误和部分异常，无法可靠隔离原生崩溃或恶意代码。原生 DLL、第三方运行时及后台任务需遵循卸载协议。
