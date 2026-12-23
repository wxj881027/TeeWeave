#ifndef TEEWEAVE_GAME_INTERNAL_H
#define TEEWEAVE_GAME_INTERNAL_H

class CGameClient;
class CRenderLayerParams;

namespace tw
{
// 仅供锁定当前构建的原生 Mod 使用。只在游戏主线程的当前回调内借用；
// 地图对象不跨 map.unload 保留，渲染参数只在地图绘制事件内非空。
struct SGameContext
{
	CGameClient *m_pGame;
	const CRenderLayerParams *m_pLayerParams;
};
}

#endif
