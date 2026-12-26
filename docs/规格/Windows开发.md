# Windows 开发、验证和打包

## 准备

只支持 Windows x64。安装 Visual Studio 2022 的桌面 C++ 工作负载、Windows SDK、CMake 3.24 或更高版本、Ninja、Python 3.10 或更高版本，以及 Rust 的 `x86_64-pc-windows-msvc` 工具链。首次构建需要取得子模块与 Cargo 依赖。所有命令均在包含 TeeWeave 源码的分支根目录执行。

```bat
git submodule update --init --recursive
git submodule status
```

- `ddnet-libs` 使用上游固定提交，`third_party/luau` 固定在 [0.751](https://github.com/luau-lang/luau/tree/658989e5a686c2983fc47bbf28c20a4733aef232)。不要把其他客户端目录作为运行时依赖。
- Vulkan 构建需要 `glslangValidator` 和 `spirv-opt`。可以通过 Vulkan SDK 提供，或在配置时指定 `-DSPIRV_OPTIMIZER_PROGRAM:FILEPATH=C:/工具目录/spirv-opt.exe`。检查 [BuildVulkanShaders.cmake](../../cmake/BuildVulkanShaders.cmake) 的查找顺序。只有 OpenGL 时使用 `-DVULKAN=OFF`，并在客户端检查中指定 `--driver OpenGL`。
- [Windows 构建入口](../../qmclient_scripts/cmake-windows.cmd) 调用 VS 的 x64 开发环境。下面使用 CMD 语法。每个命令都需要等上一个命令结束，同一目录的编译、测试、打包不能并行运行。

## 编译和行为测试

```bat
qmclient_scripts\cmake-windows.cmd -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DSERVER=ON -DTOOLS=OFF -DDOWNLOAD_GTEST=OFF -DVULKAN=ON -DPREFER_BUNDLED_LIBS=ON
qmclient_scripts\cmake-windows.cmd --build build --target game-client game-server tw_check_bins -j 8
ctest --test-dir build -C Release --output-on-failure --timeout 25 -R "^tw\."
```

`game-client` 生成 `build/TeeWeave.exe`、`build/twctl.exe` 与游戏资源。`game-server` 只供本地联机验证。`tw_check_bins` 构建独立测试、示例 DLL 及测试后端。未安装 GTest 也可运行 TeeWeave 自己的 CTest 测试。

| 测试 | 主要观察点 |
| --- | --- |
| `tw.catalog` | 清单、文件约束、重复 ID、依赖、替换选择、存储隔离、内容变更和信任 |
| `tw.luau` | 真实 VM 的加载、脚本异常、中断、内存预算、参数转换和合成游戏数据 |
| `tw.docs` | 按真实 Luau 声明语法解析导出结果，校验类型和重载 |
| `tw.platform` | 通过公共接口加载脚本与 DLL，检查依赖失效、强制重载、增量刷新、单独授权和不同运行时 |
| `tw.registry` | 对象所有权、过期句柄、主线程、重入和持久化写入配额 |
| `tw.audio` | 按需发布游戏混音窗口，检查幅值、左右顺序、并发一致性和重置 |

[teeweave/tests/abi_v1.c](../../teeweave/tests/abi_v1.c) 在编译 `tw_platform_tests` 时固定 ABI 1.0 的字段偏移和按值传递的布局。它不能代替加载旧 DLL 的运行验证。

## 真实客户端

以下脚本只从工作区复制开发产物，在 `tmp/` 下创建自己的存档和 Mod 目录。图形客户端运行在独立 Windows 桌面，不切换当前桌面。HTTP 请求指向本地不监听的临时端口，测试不依赖公共服务器。`audio` 场景使用 SDL 的 `dummy` 音频输出。

```bat
python -B qmclient_scripts/integration/client_smoke.py
python -B qmclient_scripts/integration/client_smoke.py --case mismatch
python -B qmclient_scripts/integration/client_smoke.py --case untrusted
python -B qmclient_scripts/integration/client_smoke.py --case factory
python -B qmclient_scripts/integration/settings_smoke.py --driver Vulkan
python -B qmclient_scripts/integration/settings_smoke.py --driver OpenGL --english
python -B qmclient_scripts/integration/world_smoke.py --driver OpenGL --examples --play
python -B qmclient_scripts/integration/world_smoke.py --driver Vulkan --renderer --examples --play
python -B qmclient_scripts/integration/renderer_smoke.py --driver Vulkan
python -B qmclient_scripts/integration/renderer_smoke.py --driver OpenGL
```

`client_smoke.py` 默认覆盖空载、叠加绘制、后端代理和音频。后三个指定场景检查构建不匹配、未信任和后端工厂失败时的回退。`settings_smoke.py` 用游戏本地控制台验证增量刷新、依赖停启和导出，并保留 `settings.png` 与 `options.png`。`world_smoke.py` 使用回环地址、本地临时端口和随附地图，`--renderer` 安装经测试脚本核对摘要的示例地图 DLL。`--play` 通过测试专用后端在无焦点桌面触发 DDNet 截图，附带分身、聊天、武器、绑定和计分板操作。不要把测试后端复制到玩家的 Mods 目录。

`renderer_smoke.py` 同时放入允许替换地图的 Luau 测试脚本与地图示例 DLL。未选择时验证原版优先，随后切至 DLL、切至故意报错的脚本、再切回 DLL。检查独立 HUD 的实例与地图加载和释放次数，保留四张截图用于确认回退画面。

## 设置页交互

用随仓库的 Windows SDL2 生成单独的触控测试 DLL。仅在测试脚本创建的独立桌面使用。该 DLL 不随便携包分发，未设置测试环境变量时拒绝启动。

```bat
qmclient_scripts\cmake-windows.cmd -S qmclient_scripts/integration/touch -B tmp/tw-touch -G Ninja -DCMAKE_BUILD_TYPE=Release
qmclient_scripts\cmake-windows.cmd --build tmp/tw-touch
python -B qmclient_scripts/integration/settings_smoke.py --touch --driver Vulkan
python -B qmclient_scripts/integration/settings_smoke.py --touch --driver OpenGL --english
python -B qmclient_scripts/integration/settings_smoke.py --parameters --driver Vulkan
```

`--touch` 固定使用 1280 × 720 的开发实例，将触控事件送入该实例的 SDL 队列。先启用临时脚本，检查取消、仅授权一项与撤销后的脚本权限，再在列表中选择聊天气泡，启用并打开脚本选项，修改时长，返回并禁用。通过脚本运行日志、实际授权记录和私有存储检查结果。布局变化后需要同步核对测试坐标。

`--parameters` 验证分身小窗的增量按钮、停靠选择、拖动滑块和恢复默认，核对写入值与回调错误。触控步骤间保持客户端运行，避免同时编译导致设置回调超时。

## 分身视角和文档示例

`scene_smoke.py` 在独立桌面启动本地服务器和 1920 × 1080 客户端，检查未连接、连接、拉开距离、切换控制和断开。对照切换前后主身的红帽位置，检查主画面和小窗跟随不同的角色。测试专用原生插件仅在显式设置 `TW_TEST_SCENE` 的实例中触发移动。

`tutorial_smoke.py` 从 Wiki Markdown 提取脚本。客户端在临时目录内加载并刷新 13 份示例，核对速度表的文字颜色、关闭与恢复、依赖服务、替换回退和参数页。`native_tutorial_smoke.py` 用独立 SDK 按教学文件构建并在测试副本中信任这一个 DLL，核对 Luau 获取的计算结果和导出。

```bat
python -B qmclient_scripts/integration/scene_smoke.py --driver OpenGL
python -B qmclient_scripts/integration/scene_smoke.py --driver Vulkan
python -B qmclient_scripts/integration/tutorial_smoke.py --driver Vulkan
python -B qmclient_scripts/integration/native_tutorial_smoke.py --sdk tmp/zip-check/SDK
```

## 生成中文文档站

[中文 Wiki](../wiki/README.md) 是内容源。`qmclient_scripts/wiki/build.py` 只生成清单中的页面、带教学标记的代码块、指定游戏截图和本地静态资源，不复制仓库或构建目录。先检查图片、教学文件和页面文本，再用独立公开文档仓库的 `gh-pages` 分支根目录发布。保留 `.nojekyll` 和该分支。在线版与离线版使用相同生成过程。

下面以 CMD 为例。输出目录需为空。只生成文档或随包附带文档时，不需要 Playwright。浏览器测试需要本地 Chrome，可用 `--chrome` 指定安装路径。

```bat
python -m pip install --target tmp/wiki-tools -r qmclient_scripts/wiki/requirements.txt
set "PYTHONPATH=%CD%\tmp\wiki-tools"
python -B qmclient_scripts/wiki/build.py tmp/wiki-site
python -m pip install --target tmp/wiki-browser playwright==1.56.0
set "PYTHONPATH=%CD%\tmp\wiki-browser;%PYTHONPATH%"
python -B qmclient_scripts/integration/wiki_smoke.py tmp/wiki-site
python -B qmclient_scripts/integration/tutorial_smoke.py --driver OpenGL --generated tmp/wiki-XXXXXXXX/my_speed.luau
```

最后一行将 `wiki-XXXXXXXX` 换成浏览器测试打印的目录。配置器在离线浏览器里选取琥珀色、字号 18、左边距 68、顶部 105、背景不透明度 52%，并下载脚本。客户端据此检查新位置的文字颜色及禁用和重新启用后的画面。

## 性能复测

```bat
python -B qmclient_scripts/integration/frame_times.py --rounds 3 --seconds 6
python -B qmclient_scripts/integration/frame_times.py --tiles --rounds 3 --seconds 6
python -B qmclient_scripts/integration/frame_times.py --cap 1000 --rounds 3 --seconds 6
python -B qmclient_scripts/integration/frame_times.py --render-cap 1000 --rounds 3 --seconds 6
python -B qmclient_scripts/integration/frame_times.py --installed --warmup 8 --render-cap 1000 --rounds 3 --seconds 6
```

第一条比较空载、十个空回调脚本及五个参考 Mod。第二条比较同一地图样式逐帧提交与静态几何缓存。第三条把前台与后台客户端的帧率上限设为 1000，也可指定 500。窗口失焦时，DDNet 的休眠可能让实际帧率低于设定值。第四条只用 `gfx_refresh_rate` 限制渲染帧率，可改用 `--render-cap 500`。它不限制主循环，适合在独立桌面观察高帧率下的帧间隔。产物保留在打印的临时目录，`results.json` 包含各次帧数、均值、分位数、超过 2 ms 的帧占比和 FPS。不要在后台编译时采集数据。

需要上游对照时，在隔离目录导出本仓库的 DDNet 导入提交 `d1bcadd85dfc57dbdd080aa26557f85324a9f1e2`。使用同一 `ddnet-libs`，仅在临时对照副本中停用启动时的 `pClient->ShellRegister()`，避免更改系统文件关联。在上面的配置命令中改用 `-S tmp/ref-source -B tmp/ref-build -DCLIENT_EXECUTABLE=DDNetReference`，用同一包装脚本构建该目录的 `game-client`。确认 `tmp/ref-build/DDNetReference.exe` 来自这个对照构建后，为未指定 `--tiles` 的性能命令加入 `--reference`。

## 便携包

先运行 `settings_smoke.py`。程序在启用示例前用 `tw_api` 导出了内建 API。将它打印的目录下的 `TeeWeave` 路径作为 `--api`。每次打包使用全新的输出目录。下面的 `settings-XXXXXXXX` 需要换成这次日志中的实际目录名。

```bat
python -B qmclient_scripts/package_windows.py --build build --api tmp/settings-XXXXXXXX/Vulkan/TeeWeave --output tmp/TeeWeave-Windows-x64 --zip --sdk-zip
build\teeweave\tw_api_tests.exe tmp\TeeWeave-Windows-x64\SDK\weave.d.luau
python -B qmclient_scripts/integration/portable_smoke.py tmp/TeeWeave-Windows-x64 --driver OpenGL
python -B qmclient_scripts/integration/portable_smoke.py tmp/TeeWeave-Windows-x64 --driver Vulkan
```

要让完整包和独立 SDK 都包含离线文档，先按上面的文档站步骤安装 Python 依赖，保持 `PYTHONPATH` 有效，在打包命令末尾添加 `--wiki`。完成后用浏览器打开 `SDK/wiki/index.html`。不带该参数时，打包器不需要 Markdown 或 Pygments。

打包器检查客户端、生成头文件和 API 的内部构建号，收集运行库、数据、许可、开发头文件、示例及生成的类型声明。`--zip` 生成完整便携包，`--sdk-zip` 另生成 `TeeWeave-Windows-x64-SDK.zip`。压缩后逐项校验并报告 SHA-256。用 `tw_api_tests` 检查包内实际生成的 Luau 类型声明语法。验证脚本再次复制便携包的运行文件，首次启动校对脚本开关与导出文件，第二次启动加载无清单的中文文件名脚本，第三次从另一个有自己配置和数据的临时目录启动。测试会检查空的 `save/` 缺失时能否重建，以及启动时是否误读或改写了工作目录的配置。便携包不含授权记录、玩家数据、后端测试 DLL 或服务端。安装位置需要允许写入 `save/` 和 `TeeWeave/`。

如需包含玩家插件的便携体验包，给上面的打包命令追加 `--collection --center --wiki`。这会预装玩家插件、插件中心和选装示例，全部关闭。验证这一版时给 `portable_smoke.py` 追加 `--collection`，检查默认开关、脚本内容与配套指南。独立包和总包从同一份源码生成，操作见[客户端插件](客户端插件.md)。

在已经构建的测试客户端和触控测试扩展上，运行以下脚本可分别检查搜索和确认、设置迁移及 DLL 信任、双击按键和回环服消息。统一使用临时副本和隔离桌面。

```bat
python -B qmclient_scripts/integration/browser_smoke.py --driver Vulkan
python -B qmclient_scripts/integration/upgrade_smoke.py --driver OpenGL
python -B qmclient_scripts/integration/repeat_smoke.py --driver Vulkan
```

## 独立 SDK 接入验证

先把上述两份 ZIP 解压到工作区全新的 `tmp/zip-check/` 目录。客户端包自带的 SDK 位于 `TeeWeave-Windows-x64/SDK/`，另一个独立包解压后为同级 `SDK/`。只对本次从可信源码构建的临时产物执行下列步骤，测试会在临时副本内核对并信任计数器 DLL。

```bat
qmclient_scripts\cmake-windows.cmd -S tmp/zip-check/SDK/native-example -B tmp/final-sdk-native -G Ninja -DCMAKE_BUILD_TYPE=Release
qmclient_scripts\cmake-windows.cmd --build tmp/final-sdk-native
qmclient_scripts\cmake-windows.cmd -S tmp/zip-check/SDK/map-example -B tmp/final-sdk-map -G Ninja -DCMAKE_BUILD_TYPE=Release
qmclient_scripts\cmake-windows.cmd --build tmp/final-sdk-map
python -B qmclient_scripts/integration/sdk_smoke.py tmp/zip-check/TeeWeave-Windows-x64 tmp/zip-check/SDK tmp/final-sdk-native --driver Vulkan
```

`sdk_smoke.py` 使用独立编译出的计数器和 SDK 中的 `use_counter.luau`，先检查未经信任时脚本不能使用服务。客户端运行期间用 `twctl` 按文件摘要信任、刷新、导出声明，连接本地服务器并断开，观察跨语言对象和事件。撤销信任并刷新后检查脚本依赖与导出内容。独立地图 DLL 的安装步骤见 [SDK 指南](../../teeweave/README.md)。
