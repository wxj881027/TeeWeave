#ifndef TEEWEAVE_BACKEND_LOADER_H
#define TEEWEAVE_BACKEND_LOADER_H

#include <functional>
#include <string_view>

class IGraphicsBackend;
namespace tw
{
// 只在窗口创建和销毁时运行。正常绘制直接走原有后端虚函数。
bool ActiveBackend(std::string_view Id, std::string_view Digest);
bool TryBackend(IGraphicsBackend *&pBackend, const std::function<int()> &Init);
bool ReleaseBackend(IGraphicsBackend *pBackend);
}
#endif
