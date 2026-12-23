#include <game/audio_window.h>

#include <chrono>
#include <cstdio>
#include <stdexcept>
#include <thread>

namespace
{
void Check(bool Condition, const char *pMessage)
{
	if(!Condition)
		throw std::runtime_error(pMessage);
}

void RequestAndReset()
{
	tw::CAudioWindow Audio;
	std::array<short, 1030> aStereo{};
	std::array<double, 1026> aOutput{};
	aStereo[6] = -32768;
	aStereo[7] = 16384;
	aStereo[1029] = 8192;
	Audio.Publish(aStereo.data(), 515, 48000);
	Check(Audio.Read(aOutput.data(), 1026) == 0, "unrequested audio");
	Audio.Publish(aStereo.data(), 515, 48000);
	Check(Audio.Read(aOutput.data(), 1025) == 0, "short output");
	Check(Audio.Read(aOutput.data(), 1026) == 1026, "sample count");
	Check(aOutput[0] == 48000 && aOutput[1] == 1 && aOutput[2] == -1.0 && aOutput[3] == 0.5 && aOutput.back() == 0.25, "channel order and scaling");
	Audio.Publish(aStereo.data(), 1, 44100);
	Check(Audio.Read(aOutput.data(), 1026) == 4 && aOutput[0] == 44100 && aOutput[1] == 2, "second window");
	Audio.Reset();
	Check(Audio.Read(aOutput.data(), 1026) == 0, "stale samples after reset");
}

void ConcurrentMix()
{
	tw::CAudioWindow Audio;
	std::atomic<bool> Stop = false;
	const auto Limit = std::chrono::steady_clock::now() + std::chrono::seconds(3);
	std::thread Writer([&] {
		std::array<short, 1024> aStereo{};
		unsigned Step = 0;
		while(!Stop.load() && std::chrono::steady_clock::now() < Limit)
		{
			aStereo.fill(short(++Step % 32000));
			Audio.Publish(aStereo.data(), 512, 48000);
			std::this_thread::yield();
		}
	});
	std::array<double, 1026> aOutput{};
	bool Valid = true;
	while(Valid && aOutput[1] < 100 && std::chrono::steady_clock::now() < Limit)
	{
		if(Audio.Read(aOutput.data(), 1026))
			Valid = std::all_of(aOutput.begin() + 2, aOutput.end(), [&](double v) { return v == aOutput[2]; });
		std::this_thread::yield();
	}
	Stop = true;
	Writer.join();
	Check(Valid && aOutput[1] >= 100, "inconsistent or stalled publication");
}
}

int main()
{
	try
	{
		RequestAndReset();
		ConcurrentMix();
		return 0;
	}
	catch(const std::exception &Error)
	{
		std::fprintf(stderr, "%s\n", Error.what());
		return 1;
	}
}
