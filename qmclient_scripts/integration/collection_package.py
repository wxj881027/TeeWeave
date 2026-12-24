"""从玩家实际拿到的 ZIP 验证文件集合、单包一致性和离线目录的操作路径。"""

import argparse
import csv
import re
import tempfile
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]


def verify_files(folder, session):
    checks = {}
    for line in (folder / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines():
        digest, name = line.split("  ", 1)
        assert name not in checks and re.fullmatch("[0-9a-f]{64}", digest)
        checks[name] = digest
    actual = {path.relative_to(folder).as_posix(): sha256(path.read_bytes()).hexdigest()
              for path in folder.rglob("*") if path.is_file() and path != folder / "SHA256SUMS.txt"}
    assert checks == actual
    with (folder / "catalog.csv").open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    assert len(rows) == len({row["ID"] for row in rows}) == len(list((folder / "single").glob("*.zip")))
    known = {p.read_bytes() for p in (ROOT / "teeweave/plugins/collection").glob("*/*.luau")}
    assert len(known) == len(rows)
    with ZipFile(folder / "TeeWeave-Plugins.zip") as bundle:
        files = {"TeeWeave/plugin-guides/catalog.csv", "TeeWeave/plugin-guides/index.html"}
        assert bundle.read("TeeWeave/plugin-guides/catalog.csv") == (folder / "catalog.csv").read_bytes()
        for row in rows:
            identifier = row["ID"]
            assert re.fullmatch(r"[a-z0-9-]+\.[a-z0-9-]+", identifier)
            assert re.fullmatch(r"[a-zA-Z0-9.-]+\.zip", row["压缩包"])
            script = f"TeeWeave/mods/{identifier}.luau"
            guide = f"TeeWeave/plugin-guides/{identifier}.md"
            with ZipFile(folder / "single" / row["压缩包"]) as archive:
                assert sorted(archive.namelist()) == [script, guide]
                source = archive.read(script)
                assert sha256(source).hexdigest() == row["脚本 SHA-256"]
                assert source in known and bundle.read(script) == source
                known.remove(source)
                assert bundle.read(guide) == archive.read(guide)
                assert row["名称"] in archive.read(guide).decode()
            files.update((script, guide))
        assert not known and sorted(bundle.namelist()) == sorted(files)
        # 只提取已经核对过的条目，到本次测试独占的新目录。
        bundle.extractall(session)
    print("Verified", len(rows), "single archives and matching combined payload")
    return len(rows)


def exercise(page, file, count, session, width, links):
    page.set_viewport_size({"width": width, "height": 920})
    page.goto(file.as_uri())
    visible = page.locator("section details:visible")
    assert visible.count() == count
    assert page.locator("a[download]").count() == (count + 1 if links else 0)
    if links:
        targets = page.locator("a[download]").evaluate_all("links=>links.map(a=>a.getAttribute('href'))")
        assert set(targets) == {p.relative_to(file.parent).as_posix() for p in file.parent.rglob("*.zip")}
    if width == 1440 and links:
        page.screenshot(path=session / "index.png")
    page.locator("#brand").select_option(label="Qm")
    page.locator("#kind").select_option(label="练习与保护")
    page.locator("#perm").select_option(label="game.practice")
    page.locator("#q").fill("qm.practice")
    assert visible.count() == 1
    visible.locator("summary").click()
    assert "tw_practice_exit" in visible.inner_text() and "+tw_action qm.swap" in visible.inner_text()
    assert visible.locator("tbody tr").count() > 4
    assert not page.evaluate("document.documentElement.scrollWidth > window.innerWidth")
    if width == 390 and links:
        page.screenshot(path=session / "mobile.png")
    if width == 1440 and links:
        anchor = visible.locator("a[download]")
        expected = file.parent / anchor.get_attribute("href")
        with page.expect_download() as pending:
            anchor.click()
        assert pending.value.path().read_bytes() == expected.read_bytes()
    page.locator("#perm").select_option("no")
    assert page.locator("#none").is_visible()
    page.locator("button[type=reset]").click()
    page.wait_for_function("n=>document.querySelectorAll('section details:not([hidden])').length===n", arg=count)
    page.locator("#q").fill("bc_snap_tap")
    assert visible.count() == 1 and "best.snap-tap" in visible.inner_text()


def run(folder, chrome):
    session = Path(tempfile.mkdtemp(prefix="catalog-", dir=ROOT / "tmp"))
    print("Extracted", session, flush=True)
    count = verify_files(folder, session)
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=chrome, headless=True, args=["--disable-background-networking"])
        context = browser.new_context(accept_downloads=True, offline=True, locale="zh-CN")
        page = context.new_page()
        page.set_default_timeout(8000)
        errors = []
        page.on("pageerror", lambda error: errors.append(str(error)))
        for width in (1440, 768, 390):
            exercise(page, folder / "index.html", count, session, width, True)
            exercise(page, session / "TeeWeave/plugin-guides/index.html", count, session, width, False)
        assert not errors, errors
        browser.close()
    print("PASS offline catalog, 3 widths, filters, consent, input actions, single download")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--chrome", type=Path, default=Path("C:/Program Files/Google/Chrome/Application/chrome.exe"))
    args = parser.parse_args()
    run(args.folder.resolve(), args.chrome)
