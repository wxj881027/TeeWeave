"""在隔离客户端和临时回环服务器上加载独立插件，走过出生、分身、移动、切换和卸载。"""
import argparse
import hashlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import re
import subprocess
import socket
import tempfile
import uuid

from client_smoke import ROOT, install_backend, prepare, run_client
from settings_smoke import capture, open_console, wait_for
from world_smoke import install_advanced, local_server


def check_mesh(image):
    from PIL import Image
    with Image.open(image) as shot:
        rgb = shot.convert("RGB")
        for x, y, expected in [(0.21, 0.31, (255, 0, 0)), (0.39, 0.31, (0, 255, 0)),
                               (0.39, 0.49, (0, 0, 255)), (0.21, 0.49, (255, 255, 255))]:
            actual = rgb.getpixel((round(x * shot.width), round(y * shot.height)))
            if max(abs(a - b) for a, b in zip(actual, expected)) > 36:
                raise AssertionError((x, y, actual, expected))
        middle = rgb.getpixel((round(0.3 * shot.width), round(0.4 * shot.height)))
        if abs(middle[0] - middle[2]) > 16 or middle[1] > 12 or middle[0] < 100:
            raise AssertionError(middle)
        side = round(shot.height*.2)
        x1,x2,y = round(shot.width*.5),round(shot.width*.75),round(shot.height*.1)
        colors = set()
        for u in range(4,side-4,5):
            for v in range(4,side-4,5):
                body = rgb.getpixel((x1+u,y+v))
                fragments = rgb.getpixel((x2+u,y+v))
                if max(abs(a-b) for a,b in zip(body,fragments)) > 6:
                    raise AssertionError(("skin",u,v,body,fragments))
                colors.add(body)
        if len(colors)<8 or (16,32,48) not in colors:
            raise AssertionError(("missing skin",len(colors)))
        print("Mesh colors and diagonal", middle, "skin colors", len(colors), flush=True)


def check_roll(image, tilted, ratio=None):
    import math
    from PIL import Image
    with Image.open(image) as shot:
        rgb = shot.convert("RGB")
        w,h = shot.size
        theta = 0.1 if tilted else 0.0
        c,s = math.cos(theta),math.sin(theta)
        k = c+s*max(w/h,h/w)
        marks = [(0.24,0.22,(253,8,8)), (0.74,0.42,(29,250,40)), (0.5,0.5,(25,59,239))]
        for x,y,color in marks+[(0.8,0.8,(239,50,254))]:
            if x != 0.8:
                dx,dy = w*(x-.5),h*(y-.5)
                px,py = w*.5+k*(c*dx-s*dy),h*.5+k*(s*dx+c*dy)
            else:
                px,py = x*w,y*h
            actual = rgb.getpixel((round(px), round(py)))
            if max(abs(a-b) for a,b in zip(color,actual)) > 8:
                raise AssertionError((image, x, y, px, py, actual, color))
        if not tilted:
            x, y = round(w*0.24), round(h*0.22)
            def red(u,v):
                r,g,b = rgb.getpixel((u,v))
                return r>240 and g<25 and b<25
            width = sum(red(u,y) for u in range(x-42,x+43))
            height = sum(red(x,v) for v in range(y-42,y+43))
            if height<8 or abs(width/height - (w/h)/(ratio or w/h))>0.16:
                raise AssertionError(("世界方块投影",ratio,width,height))
        print("World and HUD", "tilted" if tilted else (ratio or "reset"), flush=True)


def check_range(work, send, log):
    from PIL import Image, ImageChops

    def sample(name):
        capture(work, send, log, name)
        with Image.open(work / (name + ".png")) as image:
            return image.convert("RGB")

    def switch(command, status):
        after = len(log())
        send(command + " best.fps-fog")
        def ready():
            send("tw_list")
            return "best.fps-fog | " + status in log()[after:]
        wait_for(ready, "瓦片绘制范围 " + status)

    def changed(a, b):
        diff = ImageChops.difference(a, b).convert("L")
        w, h = diff.size
        left = diff.crop((0, h//5, w//4, 3*h//4))
        right = diff.crop((3*w//4, h//5, w, 3*h//4))
        return sum(left.histogram()[28:]) + sum(right.histogram()[28:])

    send("cl_overlay_entities 100")
    send("cl_showhud 0")
    sample("range-initial")
    small = sample("range-limited")
    switch("tw_disable", "disabled")
    full = sample("range-full")
    switch("tw_enable", "active")
    restored = sample("range-restored")
    delta, noise = changed(small, full), changed(small, restored)
    print("Range outer pixel changes", delta, "after restore", noise, flush=True)
    if delta < 1500 or noise * 3 > delta:
        raise AssertionError("主视角边缘没有出现可恢复的瓦片裁剪")
    send("cl_showhud 1")


def check_surfaces(work, send, log, event):
    from PIL import Image

    def green_pixels(name):
        capture(work, send, log, name)
        with Image.open(work / (name + ".png")) as image:
            rgb = image.convert("RGB")
            return sum(count for count, (r, g, b) in rgb.getcolors(image.width * image.height)
                       if g > 169 and g > r + 102 and g > b + 78)

    send("cl_overlay_entities 100")
    send("tw_text qm.surfaces edge hook=00FF28|solid=00FF28|ice=00FF28|death=00FF28")
    event("已更新")
    visible = green_pixels("edges")
    def toggle(command, expected):
        after = len(log())
        send(command + " qm.surfaces")
        def resolved():
            send("tw_list")
            return "qm.surfaces | " + expected in log()[after:]
        wait_for(resolved, "实体轮廓状态 " + expected)

    toggle("tw_disable", "disabled")
    hidden = green_pixels("original")
    if visible < hidden + 250:
        raise AssertionError(("实体描边开关", visible, hidden))
    print("Entity edge pixels", visible, hidden, flush=True)
    toggle("tw_enable", "active")
    restored = green_pixels("edges-restored")
    if restored < hidden + 250:
        raise AssertionError(("重新加载后丢失描边色", restored, hidden))


def run(options):
    build, folder = options.build.resolve(), options.folder.resolve()
    driver, selected, grants = options.driver, options.select, options.grants
    practice, assist, auto_dummy = options.practice, options.assist, options.auto_dummy
    partner, presses, alias = options.partner, options.presses, options.alias
    mesh, roll, brush = options.mesh, options.roll, options.brush
    draft, journal = options.draft, options.journal
    work = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="plugins-")) / driver
    print("Plugins:", work, flush=True)
    pipe = "TeeWeaveScene" + uuid.uuid4().hex
    with socket.socket() as guard, ThreadPoolExecutor(max_workers=1) as workers:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        env["TW_TEST_SCENE"] = env["TW_TEST_WINDOW_FOCUSED"] = "1"
        mods = work / "TeeWeave/mods"
        mods.mkdir(parents=True)
        known = {p.read_bytes() for p in (ROOT / "teeweave/plugins/collection").rglob("*.luau")}
        # 临时测试目录先铺开已核对原始字节的脚本，再一次性准备授权样本。
        # 客户端仍须按摘要检查授权。twctl 的交互与授权撤回另有独立验证。
        ids, policy, blocked = [], [], set()
        available = {"game.bind", "game.input", "game.control", "game.guard", "game.partner", "game.fire", "game.pointer",
                     "camera.control", "render.style", "sound.filter", "render.filter", "assets.skin", "clock.local",
                     "game.weapon", "chat.send", "chat.filter", "chat.respond", "chat.direct", "chat.drafts", "game.contacts",
                     "game.vote", "game.team", "game.practice", "game.dummy", "game.kill", "game.emote",
                     "profile.alias", "game.spectate", "game.rescue", "game.practice_move", "practice.assist"}
        if options.follow:
            if not grants:
                raise ValueError("跟随测试只在显式 --grants 下运行")
            # 将目录固定到本地保留的非监听端口，防止测试查询真实名单。
            (work / "save/ddnet-serverlist-urls.cfg").write_text(
                f"http://127.0.0.1:{guard.getsockname()[1]}/servers.json\n", encoding="ascii")
            available.add("network.follow")
        if options.record:
            available.add("practice.observe")
        if auto_dummy:
            available.add("network.dummy")
        if journal:
            available.add("files.chat")
        for src in sorted(folder.rglob("*.luau")):
            script = src.read_bytes()
            if script not in known:
                raise ValueError(f"测试包中有未识别的插件 {src.name}")
            data = script.decode("utf-8").replace("\r\n", "\n")
            match = re.search(r"^-- id=([a-z0-9._-]+)$", data, re.M)
            if not match or selected and not re.search(selected, match[1]):
                continue
            name = match[1]
            ids.append(name)
            (mods / (name + ".luau")).write_bytes(script)
            policy.append(f"enabled:{name}=1")
            requested = re.search(r"^-- permissions=(.+)$", data, re.M)
            required = re.search(r"^-- required=(.+)$", data, re.M)
            if required and (not grants or not set(required[1].split(",")).issubset(available)):
                blocked.add(name)
            if grants and requested:
                digest = hashlib.sha256(script).hexdigest()
                policy.extend(f"grant:{name}:{permission}={digest}" for permission in requested[1].split(",")
                              if permission in available)
        fixture_policy = work / "TeeWeave/policy"
        fixture_policy.mkdir(exist_ok=True)
        with (fixture_policy / "mods.ini").open("x", encoding="ascii") as fixture:
            fixture.write("\n".join(policy) + "\n")
        if journal and "qm.chat-log" not in ids:
            raise ValueError("日志验证需要 qm.chat-log")
        if not ids or len(ids) != len(set(ids)):
            raise ValueError("测试插件集合为空或 ID 重复")
        if mesh:
            shutil.copy2(Path(__file__).with_name("mesh_probe.luau"), mods)
        if roll:
            if mesh:
                raise ValueError("渐变测试需要未经旋转的世界坐标")
            shutil.copy2(Path(__file__).with_name("roll_probe.luau"), mods)
            for flag in ("game.input", "camera.control"):
                subprocess.run([work / "twctl.exe", "grant", "test.roll", flag], cwd=work, env=env, check=True,
                               timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        if alias:
            if not grants or auto_dummy:
                raise ValueError("改名验证需要 --grants 和手动连接分身")
            shutil.copy2(Path(__file__).with_name("alias_probe.luau"), mods)
            for flag in ("game.input", "profile.alias"):
                subprocess.run([work / "twctl.exe", "grant", "test.alias", flag], cwd=work, env=env, check=True,
                               timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        if presses:
            if (partner or practice or not grants or not {"best.snap-tap","best.debounce"}.issubset(ids)):
                raise ValueError("短按验证需要 Snap Tap、短按保留和 --grants，独立于分身按键和练习测试")
            env["TW_TEST_PRESSES"] = "1"
            if "rushie.precision" in ids and "entity.sensitivity" not in ids:
                env["TW_TEST_POINTER"] = "1"
        if partner:
            if practice or not {"arghena.partner", "waesta.fire"}.issubset(ids) or not grants:
                raise ValueError("分身验证需要 arghena.partner、waesta.fire、--grants，不能和本地练习同时验证")
            env["TW_TEST_PARTNER"] = "1"
        if auto_dummy and ("entity.auto-dummy" not in ids or not grants):
            raise ValueError("自动连接验证需要 entity.auto-dummy 和 --grants")
        if practice:
            if "qm.practice" not in ids or not grants:
                raise ValueError("练习验证需要 qm.practice 和 --grants")
            env["TW_TEST_PRACTICE"] = "1"
            shutil.copy2(Path(__file__).with_name("practice_consumer.luau"), mods)
            shutil.copy2(ROOT / "teeweave/plugins/practice_feedback.luau", mods)
            with (fixture_policy / "mods.ini").open("a", encoding="ascii") as fixture:
                fixture.write("enabled:example.practice-feedback=1\n")
        print("Loaded", len(ids), flush=True)
        shutil.copy2(Path(__file__).with_name("scene_probe.luau"), mods)
        shutil.copy2(Path(__file__).with_name("collection_probe.luau"), mods)
        if options.range:
            if ids != ["best.fps-fog"] or not grants:
                raise ValueError("裁剪验证仅加载 best.fps-fog，需要 --grants")
            storage = work / "TeeWeave/storage"
            storage.mkdir(exist_ok=True)
            digest = hashlib.sha256((mods / "best.fps-fog.luau").read_bytes()).hexdigest()
            settings = storage / f"mod-best.fps-fog-{digest}.dat"
            settings.write_text("tw.options=" + b"tiles=1\npercent=35\n".hex() + "\n", encoding="ascii")
        if brush:
            if not grants or draft or practice or presses or partner or not {"qm.bounds","qm.ink"}.issubset(ids):
                raise ValueError("画笔验证需要 qm.ink 和 qm.bounds 并启用 --grants")
            env["TW_TEST_BRUSH"] = "1"
            storage = work / "TeeWeave/storage"
            storage.mkdir(exist_ok=True)
            digest = hashlib.sha256((mods / "qm.bounds.luau").read_bytes()).hexdigest()
            settings = storage / f"mod-qm.bounds-{digest}.dat"
            settings.write_text("tw.options=" + b"percent=10\n".hex() + "\n", encoding="ascii")
        if draft:
            if not grants or practice or presses or partner or journal or ids not in (["qm.resume"], ["qm.drafts"]):
                raise ValueError("草稿验证需要单独加载 qm.resume 或 qm.drafts 并启用 --grants")
            env["TW_TEST_DRAFT"] = "2" if "qm.drafts" in ids else "1"
            if env["TW_TEST_DRAFT"] == "1":
                subprocess.run([work / "twctl.exe", "grant", "test.projection", "chat.dismiss"],
                               cwd=work, env=env, check=True, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        recording = options.record
        if recording and (not practice or "qm.recorder" not in ids):
            raise ValueError("轨迹验证需要 --practice 和 qm.recorder")
        if assist and (not practice or "arghena.rescue" not in ids):
            raise ValueError("协作验证需要 --practice 和 arghena.rescue")
        if assist or recording:
            storage = work / "TeeWeave/storage"
            storage.mkdir(exist_ok=True)
            digest = hashlib.sha256((mods / "qm.practice.luau").read_bytes()).hexdigest()
            settings = storage / f"mod-qm.practice-{digest}.dat"
            values = (b"share=2\nnotify=2\n" if assist else b"") + (b"track=2\n" if recording == "shared" else b"")
            if values:
                settings.write_text("tw.options=" + values.hex() + "\n", encoding="ascii")
        if assist:
            for flag in ("practice.assist", "game.practice", "game.practice_move"):
                subprocess.run([work / "twctl.exe", "grant", "test.projection", flag], cwd=work, env=env, check=True,
                               timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        if grants and "qm.skins" in ids:
            for flag in ("render.style","assets.skin"):
                subprocess.run([work / "twctl.exe", "grant", "test.projection", flag], cwd=work, env=env, check=True,
                               timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        install_backend(build, work, env, (build / "teeweave/generated/build-id.txt").read_text().strip(), "backend")
        install_advanced(build, work, env)
        logfile = work / "save/client.log"

        def log():
            return logfile.read_text(encoding="utf-8", errors="replace") if logfile.exists() else ""

        with local_server(build, work, env) as port:
            v = 3 if driver == "OpenGL" else 1
            commands = [
                "logfile client.log", "loglevel 2", "snd_enable 0", "gfx_fullscreen 0",
                "gfx_screen_width 1920", "gfx_screen_height 1080", "gfx_backgroundrender 1",
                "cl_refresh_rate 120", "cl_refresh_rate_inactive 120", "gfx_refresh_rate 120",
                "cl_show_welcome 0", "cl_motd_time 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
                "player_name Willow", "dummy_name Cedar", "player_skin bluekitty", "dummy_skin broulik",
                "cl_languagefile languages/simplified_chinese.txt", "br_indicate_finished 0",
                "cl_showchat 0", "cl_showhud_score 0", f"gfx_backend {driver}",
                f"gfx_gl_major {v}", f"gfx_gl_minor {v}", f"connect 127.0.0.1:{port}",
                f"cl_input_fifo {pipe}", "benchmark_quit 32 frames.log",
            ]
            # 初始化包含游戏素材与全部插件，仍以本次命名管道出现为准。
            process = workers.submit(run_client, work, commands, env, timeout=60)
            with open_console(pipe, timeout=37) as console:
                def send(cmd):
                    console.write((cmd + "\n").encode("ascii"))

                def event(marker, after=0):
                    def has_event():
                        lines = log()
                        for line in lines.splitlines():
                            if "teeweave:" in line and any(x in line for x in ("disabled:", "initialization failed", "budget exceeded", "callback failed")):
                                raise RuntimeError(line)
                        return marker in lines[after:]
                    wait_for(has_event, marker, 7)

                try:
                    event("TW_VIEW_SOLO")
                    event("TW_PREVIEW_PATH")
                    if grants and "qm.skins" in ids:
                        event("TW_SKIN_LOCAL")
                        event("TW_LOCAL_PET")
                    send("tw_list")
                    event("test.advanced | disabled")
                    for name in ids:
                        event(name + (" | missing required permissions" if name in blocked else " | active"))
                    if options.range:
                        check_range(work, send, log)
                    if options.follow:
                        for value in ("player 127", "follow Willow", "follow Cedar"):
                            after = len(log())
                            send("tw_text qm.follow " + value)
                            event("未更改目标", after)
                        send("tw_text qm.follow follow Nearby Tee")
                        event("已选择目标")
                        event("等待公开名单")
                        send("tw_text qm.follow follow -")
                        event("已停止跨服跟随")
                        print("Follow rejected unavailable IDs and local names, waited without a list, cancelled", flush=True)
                    if mesh:
                        event("TW_MESH")
                    if roll:
                        event("TW_ROLLED")
                    capture(work, send, log, "solo")
                    if options.surfaces:
                        if ids != ["qm.surfaces"]:
                            raise ValueError("实体边缘验证请仅加载 qm.surfaces")
                        check_surfaces(work, send, log, event)
                    if roll:
                        check_roll(work / "solo.png", True)
                        send("+tw_action test.aspect")
                        event("TW_ASPECT")
                        capture(work, send, log, "aspect")
                        check_roll(work / "aspect.png", False, 4/3)
                        send("+tw_action test.straight")
                        event("TW_UNROLLED")
                        capture(work, send, log, "straight")
                        check_roll(work / "straight.png", False)
                        send("tw_disable test.roll")
                    if mesh:
                        check_mesh(work / "solo.png")
                        send("tw_disable test.mesh")
                    if journal:
                        send("say TW_LOCAL_ARCHIVE")
                        event("TW_ACCEPTED_CHAT")
                    if alias:
                        send("+tw_action test.alias")
                        event("TW_ALIAS_REQUEST")
                        event("TW_ALIAS_SET")
                        send("tw_disable test.alias")
                        event("TW_ALIAS_RESTORED")
                    if not auto_dummy:
                        send("dummy_connect")
                    event("TW_VIEW_DUMMY")
                    send("cl_dummy 0")
                    event("TW_VIEW_MAIN")
                    if brush:
                        send("tw_enable test.advanced")
                        event("TW_POINTER_CLAMPED")
                        send("tw_disable qm.bounds")
                        event("TW_CLIP_RELEASED")
                        event("TW_BRUSH_UP")
                        send("tw_disable test.advanced")
                        capture(work, send, log, "ink")
                        ink_digest = hashlib.sha256((mods / "qm.ink.luau").read_bytes()).hexdigest()
                        book = storage / f"mod-qm.ink-{ink_digest}.dat"

                        def saved():
                            if not book.is_file():
                                return None
                            try:
                                rows = book.read_text(encoding="ascii").splitlines()
                            except (PermissionError, FileNotFoundError):
                                # 私有存储在写入期间独占文件，等待下次有界轮询。
                                return None
                            for line in rows:
                                name, _, value = line.partition("=")
                                if re.fullmatch("[0-9a-f]{64}", name):
                                    return bytes.fromhex(value)
                            return None

                        wait_for(lambda: len((saved() or b"").splitlines())>=3, "map ink saved", 5)
                        print("Map strokes",len(saved().splitlines()), flush=True)
                        after = len(log())
                        send("tw_reload")
                        event("已恢复地图笔迹", after)
                        capture(work, send, log, "ink-restored")
                        send("+tw_action qm.erase")
                        wait_for(lambda: saved()==b"", "map ink erased", 5)
                        capture(work, send, log, "ink-erased")
                        from PIL import Image

                        def stroke_pixels(name):
                            with Image.open(work / (name+".png")) as image:
                                pic = image.convert("RGB")
                                return {(x,y) for y in range(390,460) for x in range(780,1130)
                                        for r,g,b in (pic.getpixel((x,y)),) if g-r>80 and b-r>60 and g>200}

                        written = stroke_pixels("ink")
                        restored = stroke_pixels("ink-restored")
                        erased = stroke_pixels("ink-erased")
                        print("Ink pixels",len(written),len(restored),len(erased),flush=True)
                        if len(written)<1000 or len(written & restored)<len(written)*0.95 or len(written & erased)>50:
                            raise AssertionError("画笔保存、恢复或擦除后像素不符合预期")
                        after = len(log())
                        send("cl_dummy 1")
                        event("TW_VIEW_DUMMY", after)
                    elif draft:
                        send("cl_chat_reset 1")
                        send("tw_enable test.advanced")
                        event("TW_DRAFT_ENTER")
                        event("TW_DRAFT_SENT")
                        if log().index("TW_DRAFT_ENTER") > log().index("TW_DRAFT_SENT") or log().count("TW_DRAFT_SENT")!=1:
                            raise AssertionError("公聊草稿被提前或重复发送")
                        send("tw_disable test.advanced")
                        after = len(log())
                        send("cl_dummy 1")
                        event("TW_VIEW_DUMMY", after)
                    elif presses:
                        send("tw_enable test.advanced")
                        if env.get("TW_TEST_POINTER") == "1":
                            event("TW_MOUSE_RESTORED")
                        event("TW_SHORT_PRESS")
                        event("TW_SHORT_RELEASE")
                        send("tw_disable test.advanced")
                        after = len(log())
                        send("cl_dummy 1")
                        event("TW_VIEW_DUMMY", after)
                    elif partner:
                        send("tw_enable test.advanced")
                        event("TW_PARTNER_HELD")
                        send("tw_disable arghena.partner")
                        send("tw_disable waesta.fire")
                        event("TW_PARTNER_RESTORED")
                        send("tw_disable test.advanced")
                        after = len(log())
                        send("cl_dummy 1")
                        event("TW_VIEW_DUMMY", after)
                    elif practice:
                        def action(cmd, marker):
                            after = len(log())
                            send(cmd)
                            event(marker, after)
                            return log()[after:]

                        def point(cmd, marker):
                            lines = action(cmd, marker)
                            result = re.search(marker + r"\s+(\d+)\s+(-?\d+)\s+(-?\d+)", lines)
                            if result is None:
                                raise AssertionError(lines[-700:])
                            return tuple(map(int, result.groups()))

                        event("example.practice-feedback | active")
                        event("TW_STATUS 0" if assist else "TW_STATUS -1")
                        start = point("+tw_action qm.practice", "已进入本地练习")
                        if assist:
                            event("TW_STATUS 1")
                        if assist:
                            event("TW_SHARED_TEE")
                        if recording:
                            action("+tw_action qm.rec", "已开始轨迹录制" if recording == "shared" else "请授权 practice.observe")
                        action("+tw_action qm.equip", "已选择练习武器")
                        action("tw_enable test.advanced", "TW_PRACTICE_NEUTRAL")
                        saved = point("+tw_action qm.save", "已存点")
                        if assist:
                            event("TW_SAVED")
                        elif "TW_SAVED" in log() or "TW_STATUS 1" in log():
                            raise AssertionError("unshared practice was disclosed")
                        capture(work, send, log, "practice")
                        if recording == "shared":
                            event("录制已满一秒")
                            action("+tw_action qm.rec-pause", "轨迹录制暂停")
                        other = point("+tw_action qm.swap", "已切换练习角色")
                        back = point("+tw_action qm.swap", "已切换练习角色")
                        if other[0] == start[0] or back[0] != start[0] or saved[1] - start[1] < 80:
                            raise AssertionError((start, saved, other, back))
                        event("TW_VIEW_MAIN", len(log()))
                        if recording == "shared":
                            action("+tw_action qm.rec", "继续录制")
                        origin = point("+tw_action qm.origin", "已回点")
                        event("TW_VIEW_MAIN", len(log()))
                        loaded = point("kill", "已回点")
                        if origin != start or loaded != saved:
                            raise AssertionError((start, origin, saved, loaded))
                        print("Practice", start, saved, other, origin, loaded, flush=True)
                        if recording == "shared":
                            action("+tw_action qm.rec-stop", "已保存轨迹")
                            store = list(storage.glob("mod-qm.recorder-*.dat"))
                            if len(store) != 1:
                                raise AssertionError("没有独立的轨迹存档")
                            data = dict(line.split("=",1) for line in store[0].read_text().splitlines())
                            record = bytes.fromhex(data["last"])
                            if not record.startswith(b"TR1") or (record[69]-33)%4 != 3:
                                raise AssertionError("首帧没有同时保存两条轨迹")
                            print("Private recording", len(record), "bytes", flush=True)
                        elif recording:
                            if "已开始轨迹录制" in log() or list(storage.glob("mod-qm.recorder-*.dat")):
                                raise AssertionError("未共享的练习被录制")
                        exit_marker = len(log())
                        send("tw_practice_exit")
                        if assist:
                            event("TW_STATUS 0", exit_marker)
                        elif "TW_SAVED" in log() or "TW_STATUS 1" in log():
                            raise AssertionError("private save notification escaped")
                        if assist:
                            event("TW_SHARED_GONE")
                        send("tw_disable test.advanced")
                        if recording == "shared":
                            action("tw_reload", "TW_VIEW_MAIN")
                            action("+tw_action qm.ghost","轨迹回看开始")
                            send("+tw_action qm.rec-pause")
                            capture(work, send, log, "ghost")
                            action("+tw_action qm.ghost","已退出轨迹回看")
                        action("cl_dummy 1", "TW_VIEW_DUMMY")
                    else:
                        send("tw_enable test.advanced")
                        event("TW_WALK_END")
                        event("TW_VIEW_MAIN_FAR")
                        capture(work, send, log, "both")
                        send("cl_dummy 1")
                        event("TW_VIEW_DUMMY_FAR")
                    send("dummy_disconnect")
                    event("TW_VIEW_LEFT")
                    capture(work, send, log, "left")
                    if practice:
                        event("TW_VIEW_LEFT", len(log()))
                        point("+tw_action qm.practice", "已进入本地练习")
                        send("tw_disable qm.practice")
                        action("tw_enable test.advanced", "TW_WALK_END")
                    send("tw_disable " + ids[0])
                    def disabled():
                        send("tw_list")
                        return ids[0] + " | disabled" in log()
                    wait_for(disabled, "disable mod")
                    send("tw_reload")
                    send("tw_api")
                    event("Exported TeeWeave/api.md")
                    capture(work, send, log, "reloaded")
                finally:
                    send("quit")
                    process.result(timeout=12)
    for line in log().splitlines():
        if "teeweave:" in line and any(x in line for x in ("disabled:", "initialization failed", "budget exceeded", "callback failed")):
            raise RuntimeError(line)
    if journal:
        archived = list((work / "TeeWeave/chat-logs").glob("mod-qm.chat-log-*/*.log"))
        if grants:
            lines = [line for path in archived for line in path.read_text("utf8").splitlines() if "TW_LOCAL_ARCHIVE" in line]
            if len(lines) != 1 or "[public] Willow: TW_LOCAL_ARCHIVE" not in lines[0]:
                raise AssertionError(lines)
        elif archived:
            raise AssertionError("没有授予写入权限时出现了日志")
        print("Journal", len(archived), "granted", grants, flush=True)
    if alias:
        for config in (work / "save").rglob("*.cfg"):
            if "Willow临时".encode("utf-8") in config.read_bytes():
                raise AssertionError("临时名字被持久化")
    print("PASS", driver, len(ids) - len(blocked), "active,", len(blocked), "waiting for required permissions, local world, dummy switch, reload", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--driver", choices=("OpenGL", "Vulkan"), default="Vulkan")
    parser.add_argument("--folder", type=Path, default=ROOT / "teeweave/plugins/collection")
    parser.add_argument("--select", default="")
    parser.add_argument("--grants", action="store_true")
    parser.add_argument("--practice", action="store_true")
    parser.add_argument("--assist", action="store_true")
    parser.add_argument("--record", choices=("shared","private"))
    parser.add_argument("--journal", action="store_true")
    parser.add_argument("--auto-dummy", action="store_true")
    parser.add_argument("--partner", action="store_true")
    parser.add_argument("--alias", action="store_true")
    parser.add_argument("--mesh", action="store_true")
    parser.add_argument("--follow", action="store_true")
    parser.add_argument("--range", action="store_true")
    parser.add_argument("--roll", action="store_true")
    parser.add_argument("--draft", action="store_true")
    parser.add_argument("--brush", action="store_true")
    parser.add_argument("--surfaces", action="store_true")
    parser.add_argument("--presses", action="store_true")
    args = parser.parse_args()
    for path in (args.build, args.folder):
        if ROOT not in path.resolve().parents:
            raise ValueError("仅接受工作区内的构建目录和测试脚本")
    run(args)
