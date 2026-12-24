#ifndef TEEWEAVE_GAME_PRACTICE_H
#define TEEWEAVE_GAME_PRACTICE_H

#include <teeweave/sdk.h>
#include <memory>
#include <string>

class CGameClient;
class CGameWorld;
struct CNetObj_PlayerInput;

namespace tw
{
// 仅持有练习用的独立世界和几份存点。玩家断开、切换连接或卸载插件前销毁。
class CPractice
{
	struct SState;
	std::unique_ptr<SState> m_pData;
	std::string m_Owner;
	int m_Connection = -1;
	unsigned m_Take = 0;
	void CloneCollision(CGameClient &Game);
	std::unique_ptr<CGameWorld> Clone(CGameWorld &Source, bool FromGame);

public:
	CPractice();
	~CPractice();
	bool Active() const { return m_pData != nullptr; }
	bool Owns(const char *pId) const { return Active() && pId && m_Owner == pId; }
	const char *Owner() const { return m_Owner.c_str(); }
	bool Valid(CGameClient &Game) const;
	bool Begin(CGameClient &Game, const char *pOwner, bool Duo);
	void Stop(CGameClient &Game);
	void Process(CGameClient &Game, CNetObj_PlayerInput &Input, bool Running, bool Hammer);
	bool Save(int Slot);
	bool Restore(int Slot);
	bool ChangeTee();
	bool Move(float X, float Y, bool KeepVelocity);
	bool Equip(int Weapon);
	void ShareRescue(bool Enable);
	void ShareTrack(bool Enable);
	size_t Track(double *pResult) const;
	size_t ReadRescue(double *pResult) const;
	bool Rescue(int Id, float X, float Y);
	size_t Read(int Conn, double *pResult) const;
	size_t Items(double *pResult, size_t Capacity) const;
};
}

#endif
