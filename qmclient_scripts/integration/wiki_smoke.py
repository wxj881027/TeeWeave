"""用临时浏览器离线核对 Wiki、示例下载、搜索和配置器。"""
import argparse
from pathlib import Path
import tempfile
from urllib.parse import unquote

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]


def check_layout(page, file, width, destination, errors):
    page.set_viewport_size({"width": width, "height": 844 if width < 700 else 930})
    page.goto(file.as_uri())
    page.evaluate("""() => {
        for (const img of document.images) img.loading = 'eager';
    }""")
    page.wait_for_function("Array.from(document.images).every(i => i.complete && i.naturalWidth > 0)")
    if page.evaluate("document.documentElement.scrollWidth > window.innerWidth"):
        errors.append(f"{file.name} overflow at {width}")
    if width == 1440:
        ids = page.locator("[id]").evaluate_all("items => items.map(item => item.id)")
        if len(ids) != len(set(ids)):
            errors.append(f"duplicate id in {file.name}")
        if page.locator("article").count() and page.locator("article h1").count() != 1:
            errors.append(f"invalid heading in {file.name}")
        for rel in page.locator("a[href]").evaluate_all("as => as.map(a => a.getAttribute('href'))"):
            # 允许玩家主动跳转到插件仓库。离线打开站点时仍禁止任何自动联网请求。
            if rel == "https://github.com/wxj881027/TeeWeave-Mods":
                continue
            name, _, fragment = rel.partition("#")
            target = file.parent / name if name else file
            if not target.is_file() or file.parent not in target.resolve().parents:
                errors.append(f"unexpected link from {file.name} to {rel}")
            if fragment and target.suffix == ".html" and target.is_file():
                if f'id="{unquote(fragment)}"' not in target.read_text(encoding="utf-8"):
                    errors.append(f"missing anchor in {file.name}: {rel}")
        for sample in page.locator(".snippet:has([download])").all():
            path = file.parent / sample.locator("a").get_attribute("href")
            if sample.locator("code").text_content() != path.read_text(encoding="utf-8"):
                errors.append(f"download differs from {path.name}")
    if file.stem in ("index", "first-mod", "reference") and width != 768:
        page.screenshot(path=destination / f"{file.stem}-{width}.png")


def try_features(page, site, destination):
    page.goto((site / "index.html").as_uri())
    page.locator('[data-image="mini-options"]').click()
    assert page.locator(".enlarge").get_attribute("href") == "media/mini-options.png"
    page.locator("#menu").click()
    page.locator('#contents [href="first-mod.html"]').click()
    page.locator(".snippet:has([download]) .copy").first.click()
    page.get_by_text("已复制完整内容").wait_for()
    page.keyboard.press("Control+k")
    page.locator("#query").fill("weave.draw.scene")
    page.locator("#results a").first.wait_for()
    page.keyboard.press("Enter")
    page.wait_for_url("**/reference.html#*")
    page.locator("#filter").fill("weave.draw.scene")
    assert page.locator("tbody tr:visible").count() == 1
    page.locator("#filter").fill("definitelyunknown")
    assert page.locator("tbody tr:visible").count() == 0
    page.locator("#filter").fill("")
    assert page.locator("tbody tr:visible").count() >= 69
    page.goto((site / "options.html").as_uri() + "#designer")
    template = (site / "samples/my_speed.luau").read_text(encoding="utf-8")
    assert page.locator("#current-code").text_content() == template
    for key, value in {"font": 18, "opacity": 52, "left": 68, "top": 105}.items():
        page.locator("#" + key).fill(str(value))
    page.locator('[data-theme-index="2"]').click()
    badge, preview = page.locator("#badge").bounding_box(), page.locator(".preview").bounding_box()
    assert abs((badge["x"] - preview["x"]) * 300 / preview["height"] - 68) < 1
    assert page.locator("#badge").evaluate("e=>getComputedStyle(e).color") == "rgb(255, 213, 128)"
    for width in (390, 1440):
        page.set_viewport_size({"width": width, "height": 930})
        page.locator("#designer").evaluate("e=>e.scrollIntoView({block:'start'})")
        page.screenshot(path=destination / f"preview-{width}.png")
    with page.expect_download() as download:
        page.locator("#save-mod").click()
    sample = destination / "my_speed.luau"
    download.value.save_as(sample)
    assert sample.read_text(encoding="utf-8") == page.locator("#current-code").text_content() != template
    page.locator("#reset-mod").click()
    assert page.locator("#current-code").text_content() == template
    with page.expect_download() as download:
        page.goto((site / "first-mod.html").as_uri())
        page.locator('[href="samples/my_speed.luau"]').click()
    assert download.value.path().read_bytes() == (site / "samples/my_speed.luau").read_bytes()


def test_site(site, chrome):
    dest = Path(tempfile.mkdtemp(dir=ROOT / "tmp", prefix="wiki-"))
    print("Wiki:", dest, flush=True)
    errors = []
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=chrome, headless=True, args=["--disable-background-networking"])
        ctx = browser.new_context(accept_downloads=True, offline=True, locale="zh-CN")
        page = ctx.new_page()
        page.set_default_timeout(6000)
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.on("request", lambda req: errors.append("external request: " + req.url)
                if req.url.startswith(("https:", "http:")) else None)
        page.on("requestfailed", lambda req: errors.append("missing resource: " + req.url))
        pages = sorted(site.glob("*.html"))
        for width in (1440, 768, 390):
            for file in pages:
                check_layout(page, file, width, dest, errors)
        try_features(page, site, dest)
        browser.close()
    if errors:
        raise AssertionError(errors)
    print(f"PASS: {len(pages)} offline pages, three screen sizes, navigation, search, preview, copy and downloads")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("site", type=Path)
    parser.add_argument("--chrome", type=Path, default=Path("C:/Program Files/Google/Chrome/Application/chrome.exe"))
    args = parser.parse_args()
    test_site(args.site.resolve(), args.chrome)
