#ifndef TEEWEAVE_GAME_PREVIEW_H
#define TEEWEAVE_GAME_PREVIEW_H

#include <cstddef>
#include <memory>

class CCollision;
class CGameClient;
struct CNetObj_PlayerInput;

namespace tw
{
// 对一个独立的角色核心做短距离推演，同一快照共享步数上限。
class CPreview
{
	std::unique_ptr<CCollision> m_pView;
	int m_Steps = 0;
	CCollision &View(CGameClient &Game);

public:
	CPreview();
	~CPreview();
	void Reset();
	void NewSnapshot() { m_Steps = 0; }
	size_t Trace(CGameClient &Game, int Id, int Ticks, const CNetObj_PlayerInput &Input, double *pOut);
};
}
#endif
