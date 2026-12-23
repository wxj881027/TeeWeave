#include "bridge.h"

#include <game/client/gameclient.h>

namespace tw
{
bool CBridge::ValidSprites(const TwValue &Batch)
{
	if(Batch.size > 6 * 1024 || Batch.size % 6 || (Batch.size && !Batch.data))
		return false;
	const auto *p = static_cast<const double *>(Batch.data);
	// 整批校验在分配容器和开启绘制前完成。
	for(size_t i = 0; i < Batch.size; i += 6)
		if(!Fits(p[i]) || !Fits(p[i + 1]) || !Fits(p[i + 2]) || !Fits(p[i + 3]) || !Fits(p[i + 4]) || !ValidColor(p[i + 5]))
			return false;
	return true;
}

bool CBridge::Cache(const char *pOwner, int Id, const TwValue &Batch)
{
	const size_t Count = Batch.size / 6;
	if(!m_HasMap || !Count || m_Uploads >= 64 || m_CachedBatches >= 1024 || m_CachedQuads + Count > 262144)
		return false;
	auto &Batches = m_Batches[pOwner];
	if(Batches.m_Items.size() >= 256 || Batches.m_Quads + Count > 65536)
		return false;
	auto [It, Added] = Batches.m_Items.try_emplace(Id);
	if(!Added)
		return false;
	auto &Entry = It->second;
	auto *pGraphics = m_Game.Graphics();
	Entry.m_Container = pGraphics->CreateQuadContainer(false);
	if(Entry.m_Container == -1)
	{
		Batches.m_Items.erase(It);
		return false;
	}
	// DDNet 会复用容器槽位。显式关闭逐次上传，填充后一次提交给原有图形线程。
	pGraphics->QuadContainerChangeAutomaticUpload(Entry.m_Container, false);
	pGraphics->QuadsSetSubset(0.f, 0.f, 1.f, 1.f);
	const auto *p = static_cast<const double *>(Batch.data);
	for(size_t i = 0; i < Batch.size; i += 6)
	{
		const float W = float(p[i + 2]), H = float(p[i + 3]);
		const IGraphics::CQuadItem Item{float(p[i]) - W / 2.f, float(p[i + 1]) - H / 2.f, W, H};
		pGraphics->QuadsSetRotation(float(p[i + 4]));
		pGraphics->SetColor(Color(p[i + 5]));
		if(pGraphics->QuadContainerAddQuads(Entry.m_Container, &Item, 1) < 0)
		{
			pGraphics->QuadContainerChangeAutomaticUpload(Entry.m_Container, true);
			pGraphics->DeleteQuadContainer(Entry.m_Container);
			Batches.m_Items.erase(It);
			return false;
		}
	}
	pGraphics->QuadsSetRotation(0.f);
	pGraphics->QuadContainerUpload(Entry.m_Container);
	pGraphics->QuadContainerChangeAutomaticUpload(Entry.m_Container, true);
	Entry.m_Size = Count;
	Batches.m_Quads += Count;
	m_CachedQuads += Count;
	++m_CachedBatches;
	++m_Uploads;
	return true;
}

void CBridge::FreeBatch(SBatches &Batches, SBatch &Batch)
{
	m_Game.Graphics()->DeleteQuadContainer(Batch.m_Container);
	m_CachedQuads -= Batch.m_Size;
	Batches.m_Quads -= Batch.m_Size;
	--m_CachedBatches;
}

void CBridge::ClearBatches(bool KeepRetained)
{
	std::erase_if(m_Batches, [this, KeepRetained](auto &Pair) {
		if(KeepRetained && m_Platform.Retained(Pair.first))
			return false;
		auto &Batches = Pair.second;
		for(auto &[Id, Batch] : Batches.m_Items)
			FreeBatch(Batches, Batch);
		return true;
	});
}

void CBridge::RegisterBatches()
{
	m_Platform.Register("draw.cache", "number,numbers->bool", "", "Cache a static draw.sprites batch by private integer ID while drawing a map. False for duplicate ID or quota. Does not draw.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Id = pCall->args[0].number;
		const auto &Batch = pCall->args[1];
		if(!Self.m_Drawing || !Index(Id, INT32_MAX) || !ValidSprites(Batch))
			return TwError("invalid draw.cache or outside drawing event");
		return TwBool(Self.Cache(pCall->caller, int(Id), Batch));
	}, this);
	m_Platform.Register("draw.cached", "number->bool", "", "Draw your cached batch in the active view. False if unavailable or expired.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Id = pCall->args[0].number;
		if(!Self.m_Drawing || !Index(Id, INT32_MAX))
			return TwError("invalid draw.cached or outside drawing event");
		const auto Owner = Self.m_Batches.find(pCall->caller);
		if(Owner == Self.m_Batches.end())
			return TwBool(false);
		const auto &Items = Owner->second.m_Items;
		const auto It = Items.find(int(Id));
		if(It == Items.end())
			return TwBool(false);
		CCanvas Canvas(Self, pCall->caller);
		auto *pGraphics = Self.m_Game.Graphics();
		pGraphics->TextureClear();
		pGraphics->RenderQuadContainer(It->second.m_Container, int(It->second.m_Size));
		return TwBool(true);
	}, this);
	m_Platform.Register("draw.release", "number->bool", "", "Release your cached batch. The host also clears it on map reset or mod unload.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Id = pCall->args[0].number;
		auto Owner = Self.m_Batches.find(pCall->caller);
		if(!Index(Id, INT32_MAX) || Owner == Self.m_Batches.end())
			return TwBool(false);
		auto &Batches = Owner->second;
		const auto It = Batches.m_Items.find(int(Id));
		if(It == Batches.m_Items.end())
			return TwBool(false);
		Self.FreeBatch(Batches, It->second);
		Batches.m_Items.erase(It);
		return TwBool(true);
	}, this);
}
}
