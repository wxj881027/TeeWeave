# 自定义图形后端

这是绑定具体构建的高级原生接口。一个后端接管客户端的窗口、命令缓冲执行、渲染线程调度和图形资源管理。只在进程启动时选择，切换或撤销后需要退出并重启客户端。普通 Mod 热重载不会卸载当前后端。

## 接入

1. 使用目标客户端的源码、生成文件、MSVC 工具链、架构、CRT 及编译配置。实现该版本 `src/engine/client/graphics_threaded.h` 中的 `IGraphicsBackend`，遵守 `CCommandBuffer` 的布局、所有权和完成时序。
2. 定义 `TW_BACKEND_BUILD`，包含 `<teeweave/backend.h>` 与构建时生成的 `<teeweave/build.h>`。导出 `TeeWeaveBackend`，返回 DLL 内静态存储的 `TwBackend`。校验宿主传入的构建标识，错配时返回空指针。
3. 将 DLL 和 `manifest.ini` 放入客户端旁的 `TeeWeave/mods/<目录名>/`。以下示例对应 [测试后端](test_backend.cpp)。将 build 一行的值替换为目标构建的 `TW_BUILD_ID`，去掉字符串引号。

```ini
[mod]
id=test.backend
library=TwBackendFixture.dll
build=目标构建标识
replaces=backend
```

4. 退出客户端，确认 DLL 来源与摘要可信后执行 `twctl info test.backend`、`twctl trust test.backend`、`twctl select backend test.backend`。恢复原版用 `twctl select backend original`。每次更新 DLL 都需要重新信任。原生代码具有与客户端相同的进程权限。

## 调用与所有权

- 后端初始化早于普通 Mod，包必须独立运行，不能声明其他 Mod 依赖或同时替换其他槽位。加载器校验信任、构建标识、入口、描述符及 ID。多个候选没有有效选择时保留原版。
- `create(host)` 借用宿主表。加载器只调用一次 `Init`。工厂返回空指针、初始化失败或描述不符时回到原版初始化流程。工厂失败必须自行清理部分资源，初始化失败时后端也必须可调用 `Shutdown`。
- 宿主先调用 `Shutdown`，由后端停止线程、等待 GPU 完成、释放驱动资源和窗口。宿主随后调用 DLL 的 `destroy` 释放对象，最后卸载 DLL。插件不得让异常越过接口。进程内原生崩溃无法保证恢复。
- 测试夹具用 [CForwardingBackend](forwarding.h) 包装 `host->createDefault()` 得到的后端。在 `RunBuffer` 中统计提交和命令数，转发到原版实现，析构时记入日志并调用 `host->destroyDefault()`。它可以验证命令提交和生命周期，未独立实现 GPU 驱动。
- 设置进程环境变量 `TW_TEST_BACKEND_FAIL=1` 验证创建失败回退。私有桌面截图测试还会使用 `TW_TEST_WINDOW_FOCUSED=1`。这两个测试开关只由示例夹具读取。
- 普通 SDK 的跨版本兼容承诺不适用于该接口。更改整个客户端的线程或资源所有权约定仍需要修改主仓库。
