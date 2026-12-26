"""用 DDNet 自带 benchmark_quit 对比固定场景的帧间隔，不把图形帧率当成输入延迟。"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import re
import shutil
import socket
import statistics
import tempfile
import time
import uuid

from client_smoke import ROOT, DRIVERS, prepare, run_client
from settings_smoke import open_console, wait_for
from world_smoke import install_tiles, local_server


def measure(build, work, driver, case, seconds, cap, render_cap, warmup=2):
    with socket.socket() as guard:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}", reference=case == "upstream")
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        tiles = case in ("immediate", "cached")
        if tiles:
            install_tiles(build, work, env, immediate=case == "immediate")
        if case == "installed":
            # 对比空载和只安装不启用。使用独立包的文件名，保留原始的默认开关。
            sources = list((ROOT / "teeweave/plugins/collection").glob("*/*.luau"))
            if not sources:
                raise RuntimeError("no player plugins")
            for source in sources:
                shutil.copy2(source, mods / (source.parent.name.lower() + "." + source.name))
        if case == "callbacks":
            for i in range(10):
                (mods / f"script{i}.luau").write_text(
                    'weave.on("frame", function(dt) end)\nweave.on("hud.draw", function(w, h) end)\n',
                    encoding="utf-8")
        if case == "examples":
            for src in (ROOT / "teeweave/examples").glob("*.luau"):
                shutil.copy2(src, mods)
        pipe = "TeeWeaveBench" + uuid.uuid4().hex
        logfile = work / "save/client.log"
        version = 3 if driver == "OpenGL" else 1
        with local_server(build, work, env) as port, ThreadPoolExecutor(max_workers=1) as worker:
            client = worker.submit(run_client, work, [
                "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1280", "gfx_screen_height 720", "gfx_backgroundrender 1",
                "gfx_vsync 0", f"cl_refresh_rate {cap}", f"cl_refresh_rate_inactive {cap}", f"gfx_refresh_rate {render_cap}",
                "cl_show_welcome 0", "cl_motd_time 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                "player_name TeeWeaveBench", "br_indicate_finished 0", f"gfx_backend {driver}",
                f"gfx_gl_major {version}", f"gfx_gl_minor {version}", f"cl_input_fifo {pipe}",
                f"connect 127.0.0.1:{port}",
            ], env, timeout=warmup + seconds + 24)
            with open_console(pipe) as console:
                wait_for(lambda: logfile.exists() and "'TeeWeaveBench' entered and joined" in
                         logfile.read_text(encoding="utf-8", errors="replace"), "client did not enter map", timeout=8)
                # 固定预热窗口。只在进图后开始测速，排除窗口、着色器和地图初始化。
                time.sleep(warmup)
                console.write(f"benchmark_quit {seconds} frames.log\n".encode("ascii"))
                wait_for(lambda: (work / "frames.log").exists(), "benchmark did not start")
            client.result(timeout=26)
    log = logfile.read_text(encoding="utf-8", errors="replace")
    if f"Created {driver} " not in log:
        raise RuntimeError("unexpected driver")
    if case != "upstream":
        if tiles and ("TW_TILES_BACKGROUND" not in log or "TW_TILES_FOREGROUND" not in log or
                      (("TW_TILES_CACHE_HIT" in log) != (case == "cached"))):
            raise RuntimeError("unexpected tile rendering path")
        expected = 0 if case == "installed" else len(list(mods.glob("*.luau"))) + int(tiles)
        if f"| {expected} mods active." not in log:
            raise RuntimeError("unexpected mod count")
        if any("teeweave:" in line and any(x in line for x in ("failed", "disabled:", "exceeded")) for line in log.splitlines()):
            raise RuntimeError("mod failed during measurement")
    elif "mods active." in log:
        raise RuntimeError("expected a reference build")
    samples = [int(x) for x in re.findall(rb"Frametime (\d+) us", (work / "frames.log").read_bytes())]
    if len(samples) < 100 or sum(samples) < seconds * 950000:
        raise RuntimeError("incomplete frametime data")
    percentiles = statistics.quantiles(samples, n=100, method="inclusive")
    return dict(case=case, driver=driver, cap=cap, render_cap=render_cap, warmup=warmup,
                frames=len(samples), mean_us=round(statistics.mean(samples), 2),
                over_2ms_pct=round(100 * sum(t > 2000 for t in samples) / len(samples), 3),
                median_us=statistics.median(samples), p95_us=percentiles[94], p99_us=round(percentiles[98], 1),
                fps=round(1e6/statistics.mean(samples), 1))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--rounds", type=int, default=3, choices=range(1, 6))
    parser.add_argument("--seconds", type=int, default=6, choices=range(3, 11))
    parser.add_argument("--driver", choices=DRIVERS)
    parser.add_argument("--warmup", type=int, default=2, choices=range(2, 9), help="进图后预热秒数，和正式采样时间分开记录")
    limit = parser.add_mutually_exclusive_group()
    limit.add_argument("--cap", choices=(0, 500, 1000), type=int, default=0, help="前后台客户端更新频率，默认为 0（不限制）")
    limit.add_argument("--render-cap", choices=(500, 1000), type=int, default=0, help="只限制渲染帧率，保持客户端更新不限频")
    comparison = parser.add_mutually_exclusive_group()
    comparison.add_argument("--installed", action="store_true", help="对比空载和已安装但关闭全部玩家插件")
    comparison.add_argument("--tiles", action="store_true", help="对比相同视图的逐帧提交与静态四边形缓存")
    comparison.add_argument("--reference", action="store_true", help="额外使用工作区内已关闭 ShellRegister 的 DDNetReference 对照构建")
    args = parser.parse_args()
    (ROOT / "tmp").mkdir(exist_ok=True)
    out = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="frame-times-"))
    print("Output:", out, flush=True)
    cases = (["upstream"] if args.reference else []) + ["empty", "callbacks", "examples"]
    if args.tiles:
        cases = ["immediate", "cached"]
    elif args.installed:
        cases = ["empty", "installed"]
    results = []
    for iteration in range(args.rounds):
        for selected in ([args.driver] if args.driver else DRIVERS):
            offset = iteration % len(cases)
            for case in cases[offset:] + cases[:offset]:
                row = measure(args.build.resolve(), out / f"{selected}-{case}-{iteration}", selected, case, args.seconds, args.cap, args.render_cap, args.warmup)
                print(row, flush=True)
                results.append(row)
                (out / "results.json").write_text(json.dumps(results, indent=2), encoding="utf-8")
