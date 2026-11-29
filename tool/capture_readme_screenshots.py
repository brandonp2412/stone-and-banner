#!/usr/bin/env python3
"""Capture real web gameplay for the README and Fastlane in isolated browser profiles.

Run: uv run --with patchright==1.64.4 python tool/capture_readme_screenshots.py
Requires a Patchright Chromium browser (patchright install chromium).
The script never accesses the player's browser profile or saved matches.
"""

import argparse
import asyncio
import os
import re
import json
import subprocess
from urllib.parse import urlparse, unquote
from pathlib import Path

from patchright.async_api import async_playwright, expect
from screenshot_status_bar import STATUS_BAR_HEIGHT, capture_with_status_bar


async def dismiss_hints(page):
    for _ in range(5):
        got_it = page.get_by_text("Got it", exact=True).first
        if await got_it.count() and await got_it.is_visible():
            await got_it.click(force=True)
            await page.wait_for_timeout(200)
        else:
            break


def fresh_replay(scene="board"):
    root = Path(__file__).resolve().parent.parent
    config_path = root / ".dart_tool/package_config.json"
    config = json.loads(config_path.read_text())
    sdk = Path(unquote(urlparse(config["flutterRoot"]).path))
    dart = sdk / "bin/cache/dart-sdk/bin" / ("dart.exe" if os.name == "nt" else "dart")
    result = subprocess.run(
        [str(dart), f"--packages={config_path}", str(root / "tool/make_screenshot_replay.dart"), scene],
        check=True, capture_output=True, text=True, timeout=120, cwd=root,
    )
    replay = result.stdout.strip()
    json.loads(replay)
    return replay


async def screenshot(page, destination, expected_size, compositor, width, height, scale):
    await page.wait_for_timeout(600)
    visible = await page.locator("body").inner_text()
    labels = await page.locator("[aria-label]").evaluate_all(
        "nodes => nodes.map(node => node.getAttribute('aria-label')).join('\\n')"
    )
    visible += "\n" + labels
    forbidden = re.search(
        r"\b(?:catan|settlements?|knights?|barbarians?|robber|aqueduct|metropolis)\b|longest road|victory points?|progress cards?",
        visible, re.IGNORECASE,
    )
    if forbidden:
        raise AssertionError(f"Old terminology in {destination}: {forbidden.group()}")
    if destination.parent.name == "desktop":
        await page.screenshot(path=str(destination), animations="disabled", scale="device")
    else:
        await capture_with_status_bar(page, compositor, destination, width, height, scale)
    import struct
    data = destination.read_bytes()
    assert data.startswith(b"\x89PNG\r\n\x1a\n"), destination
    width, height = struct.unpack(">II", data[16:24])
    assert (width, height) == expected_size, (destination, width, height)
    assert data[24:26] == bytes([8, 2]), f"Expected 24-bit RGB PNG: {destination}"
    assert len(data) <= 8 * 1024 * 1024, f"Screenshot exceeds 8 MB: {destination}"
    print(f"Captured {destination}", flush=True)


# CSS viewport dimensions exercise the actual responsive layouts; device scale
# factors yield the store image sizes without stretching or post-processing.
PROFILES = (
    ("phoneScreenshots", 432, 768, 2.5),
    ("sevenInchScreenshots", 960, 540, 2),
    ("tenInchScreenshots", 1280, 720, 2),
    ("phoneLandscape", 768, 432, 2.5),
    ("desktop", 1440, 900, 1),
)


async def enable_semantics(page):
    await page.locator("flt-semantics-placeholder").evaluate(
        "el => el.click()", timeout=30000
    )


async def click_text(page, label):
    # Flutter controls can appear as text nodes or accessible labels.
    target = page.get_by_text(label, exact=True).or_(
        page.get_by_label(label, exact=True)
    ).first
    await target.click(timeout=15000)
    await page.mouse.move(0, 0)


STORE_NAMES = (
    "01-board.png", "02-trade.png", "03-realm.png", "04-setup.png",
    "05-build.png", "06-cards.png", "07-multiplayer.png", "08-results.png",
)
STORE_PROFILES = ("phoneScreenshots", "sevenInchScreenshots", "tenInchScreenshots")
THEMES = ("dark", "light")


async def capture_profile(browser, args, replays, profile, theme):
    category, width, height, scale = profile
    destination = args.output / theme / category
    destination.mkdir(parents=True, exist_ok=True)
    expected = (round(width * scale), round(height * scale))
    desktop = category == "desktop"
    context = await browser.new_context(
        viewport={"width": width, "height": height if desktop else height - STATUS_BAR_HEIGHT},
        device_scale_factor=scale, reduced_motion="reduce", color_scheme=theme,
    )
    await context.add_init_script(
        "localStorage.setItem('flutter.gameplay_hints_enabled', 'false');"
        f"localStorage.setItem('flutter.themeMode', JSON.stringify('{theme}'));"
    )
    page = await context.new_page()
    body = page.locator("body")
    compositor_context = await browser.new_context(viewport={"width": expected[0], "height": expected[1]}, device_scale_factor=1)
    compositor = await compositor_context.new_page()
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))

    async def home():
        await page.goto(args.url, wait_until="domcontentloaded", timeout=45000)
        await enable_semantics(page)
        await page.get_by_text("New local match", exact=True).wait_for(timeout=30000)

    async def snap(name):
        await page.mouse.move(0, height - (0 if desktop else STATUS_BAR_HEIGHT) - 1)
        await screenshot(page, destination / name, expected, compositor, width, height, scale)

    async def open_home(label, name):
        await home()
        await click_text(page, label)
        await snap(name)

    async def load(scene):
        session = json.dumps({"version": 2, "replay": replays[scene], "computerSeats": []})
        await page.evaluate("""session => {
            localStorage.setItem('flutter.stone_banner_local_session_v2', JSON.stringify(session));
        }""", session)
        await home()
        await click_text(page, "Continue saved match")
        ready = page.get_by_text("I'm ready", exact=True)
        try:
            await ready.wait_for(timeout=3500)
            await ready.click()
        except Exception:
            if scene != "finished":
                raise
        await page.wait_for_timeout(650)
        await dismiss_hints(page)

    async def actions():
        if width < 900:
            await click_text(page, "Actions")

    async def tab(label):
        # Native TabBar exposes semantic tab targets, including duplicated labels
        # from the tooltip and visible text. Do not guess tab count or coordinates.
        target = page.get_by_role("tab", name=re.compile(rf"^{label}(?: \d+)?(?: {label})?$"))
        await target.click(timeout=15000)
        await page.mouse.move(0, 0)
        await page.wait_for_timeout(350)

    try:
        await home()
        await snap("09-home.png")
        await click_text(page, "New local match")
        await page.get_by_text("Game options", exact=True).wait_for()
        await snap("04-setup.png")
        await click_text(page, "Hot-seat")
        await click_text(page, "6 players")
        await snap("10-hot-seat-six-players.png")
        await click_text(page, "Vs bots")
        await snap("11-bot-setup.png")
        for label, name in [
            ("Learn the rules", "12-rules.png"),
            ("Settings", "13-settings.png"),
            ("Friends", "14-friends.png"),
            ("Match history", "15-match-history.png"),
            ("Import replay", "16-import-replay.png"),
            ("Host / join multiplayer", "07-multiplayer.png"),
        ]:
            await open_home(label, name)
        await home()
        await load("setup")
        await snap("17-placement.png")
        await load("roll")
        await snap("18-roll.png")
        await load("board")
        await snap("01-board.png")
        await actions()
        await snap("05-build.png")
        await tab("Realm")
        await expect(body).to_contain_text("Town Developments", use_inner_text=True, timeout=10000)
        await snap("03-realm.png")
        await tab("Trade")
        await page.get_by_text("Player trade", exact=True).wait_for(timeout=10000)
        await snap("19-trade-market.png")
        await click_text(page, "Player trade")
        await expect(body).to_contain_text("Send offer", use_inner_text=True, timeout=10000)
        await snap("02-trade.png")
        await click_text(page, "Bank")
        await snap("20-bank-trade.png")
        await load("cards")
        await actions()
        await tab("Cards")
        await expect(body).to_contain_text("Strategy hand", use_inner_text=True, timeout=10000)
        await snap("06-cards.png")
        await load("finished")
        await page.get_by_text("Play again", exact=True).wait_for(timeout=10000)
        await snap("08-results.png")
        if errors:
            raise RuntimeError(f"Page errors in {category}/{theme}: {errors}")
    except Exception:
        await page.screenshot(path=f"/tmp/stone-capture-{category}-{theme}-error.png")
        print(await body.inner_text(), flush=True)
        raise
    finally:
        await context.close()
        await compositor_context.close()


def build_gallery(captures, destination, profiles):
    import html
    import shutil
    import tempfile
    destination.parent.mkdir(parents=True, exist_ok=True)
    labels = {"phoneScreenshots": "Phone portrait", "phoneLandscape": "Phone landscape",
              "sevenInchScreenshots": "7-inch tablet", "tenInchScreenshots": "10-inch tablet",
              "desktop": "Desktop"}
    with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
        gallery = Path(temp) / "gallery"
        shutil.copytree(captures, gallery)
        sections = []
        for category, width, height, scale in profiles:
            image_width, image_height = round(width * scale), round(height * scale)
            panels = []
            for theme in THEMES:
                cards = []
                for file in sorted((gallery / theme / category).glob("*.png")):
                    title = file.stem[3:].replace("-", " ").capitalize()
                    path = file.relative_to(gallery).as_posix()
                    cards.append(f'<a href="{path}"><img loading="lazy" src="{path}" width="{image_width}" height="{image_height}" alt="{html.escape(title)}"><span>{html.escape(title)}</span></a>')
                panels.append(f'<div data-panel="{theme}"{" hidden" if theme != "dark" else ""}><h2>{labels[category]} · {len(cards)} screenshots</h2><div class="screens {category}">{"".join(cards)}</div></div>')
            sections.append(f'<section id="{category}">{"".join(panels)}</section>')
        links = " ".join(f'<a href="#{p[0]}">{labels[p[0]]}</a>' for p in profiles)
        buttons = " ".join(f'<button data-choice="{theme}" aria-pressed="{str(theme == "dark").lower()}">{theme.title()}</button>' for theme in THEMES)
        (gallery / "index.html").write_text(
            '<!doctype html><html lang="en" data-theme="dark"><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1">'
            '<title>Stone &amp; Banner screenshots</title><style>'
            ':root{color-scheme:dark;--bg:#172b33;--fg:#eee;--card:#20343c;--link:#efd6a3}'
            ':root[data-theme=light]{color-scheme:light;--bg:#faf7ef;--fg:#263238;--card:#eee9df;--link:#805720}'
            'body{font:16px system-ui;margin:24px;background:var(--bg);color:var(--fg)}'
            'nav{display:flex;gap:12px;flex-direction:column;position:sticky;top:0;z-index:1;background:var(--bg);padding:12px 0}'
            'nav div{display:flex;gap:12px;align-items:center;flex-wrap:wrap}'
            'button{font:inherit;color:var(--fg);background:var(--card);border:1px solid transparent;border-radius:999px;padding:7px 14px;cursor:pointer}'
            'button[aria-pressed=true]{border-color:var(--link);color:var(--link)}'
            'a{color:var(--link);text-decoration:none}.screens{display:grid;grid-template-columns:repeat(auto-fill,minmax(360px,1fr));gap:16px}'
            '.phoneScreenshots{grid-template-columns:repeat(auto-fill,minmax(200px,1fr))}'
            '.screens a{display:flex;flex-direction:column;gap:8px;background:var(--card);border-radius:12px;padding:12px}'
            'img{display:block;width:100%;height:auto;object-fit:contain;border-radius:5px;background:var(--bg)}section{scroll-margin-top:calc(var(--nav-height,120px) + 12px)}'
            '@media(max-width:500px){.screens,.phoneScreenshots{grid-template-columns:1fr}}'
            '</style><h1>Stone &amp; Banner screenshots</h1><p>Sample matches · Click any image for full resolution.</p>'
            f'<nav><div role="group" aria-label="Screenshot theme">{buttons}</div><div>{links}</div></nav>{"".join(sections)}'
            '<script>const nav=document.querySelector("nav");const resize=()=>document.documentElement.style.setProperty("--nav-height",nav.offsetHeight+"px");resize();new ResizeObserver(resize).observe(nav);'
            'const choices=[...document.querySelectorAll("[data-choice]")];function select(theme){document.documentElement.dataset.theme=theme;'
            'for(const panel of document.querySelectorAll("[data-panel]"))panel.hidden=panel.dataset.panel!==theme;'
            'for(const button of choices)button.setAttribute("aria-pressed",String(button.dataset.choice===theme));}'
            'for(const button of choices)button.addEventListener("click",()=>{const section=[...document.querySelectorAll("section")].reverse().find(s=>s.getBoundingClientRect().top<=nav.getBoundingClientRect().bottom+24);select(button.dataset.choice);if(section)section.scrollIntoView();});</script></html>',
            encoding="utf-8",
        )
        if destination.exists():
            shutil.rmtree(destination)
        gallery.rename(destination)


async def main(args):
    import shutil
    import tempfile
    replays = {scene: fresh_replay(scene) for scene in ("board", "setup", "roll", "cards", "finished")}
    if args.replay:
        replays["board"] = args.replay.read_text()
    profiles = [p for p in PROFILES if not args.profile or p[0] == args.profile]
    themes = [t for t in THEMES if not args.theme or t == args.theme]
    output = args.output
    with tempfile.TemporaryDirectory(prefix="stone-screens-") as temp:
        args.output = Path(temp)
        async with async_playwright() as p:
            launch = {"headless": True, "args": ["--no-sandbox", "--disable-dev-shm-usage"]}
            if args.chromium:
                launch["executable_path"] = args.chromium
            browser = await p.chromium.launch(**launch)
            try:
                limit = asyncio.Semaphore(4)

                async def capture_limited(profile, theme):
                    async with limit:
                        await capture_profile(browser, args, replays, profile, theme)

                await asyncio.gather(*(capture_limited(profile, theme)
                                       for profile in profiles for theme in themes))
            finally:
                await browser.close()
        if args.profile or args.theme:
            shutil.copytree(args.output, args.gallery, dirs_exist_ok=True)
            return
        build_gallery(args.output, args.gallery, profiles)
        export_store_images(args.output, output, args.desktop_output)


def export_store_images(captures, android_output, desktop_output):
    import shutil

    def copy_set(category, target, names):
        target.mkdir(parents=True, exist_ok=True)
        if len(names) != 8 or len(set(names)) != 8:
            raise ValueError(f"Expected exactly eight distinct screenshots for {category}")
        output_names = set()
        for index, name in enumerate(names, 1):
            output_name = f"{index:02}-{name[3:]}"
            shutil.copyfile(captures / "dark" / category / name, target / output_name)
            output_names.add(output_name)
        for file in target.iterdir():
            if file.is_file() and file.suffix.lower() in {".png", ".jpg", ".jpeg"} and file.name not in output_names:
                file.unlink()
        assert len(output_names) == len(list(target.glob("*.png"))) == 8

    # Large layouts already show the Build panel in the board screenshot.
    wide_names = tuple("09-home.png" if name == "05-build.png" else name
                       for name in STORE_NAMES)
    for category in STORE_PROFILES:
        copy_set(category, android_output / category,
                 STORE_NAMES if category == "phoneScreenshots" else wide_names)
    copy_set("desktop", desktop_output, wide_names)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default="https://brandonp2412.github.io/stone-and-banner/")
    parser.add_argument("--output", type=Path, default=Path("fastlane/metadata/android/en-US/images"))
    parser.add_argument("--replay", type=Path, help="Capture this replay instead of generating an independent match")
    parser.add_argument("--chromium", default=os.environ.get("CHROMIUM_EXECUTABLE"))
    parser.add_argument("--desktop-output", type=Path, default=Path("fastlane/screenshots"))
    parser.add_argument("--gallery", type=Path, default=Path("build/screenshot-gallery"))
    parser.add_argument("--profile", choices=[p[0] for p in PROFILES])
    parser.add_argument("--theme", choices=THEMES)
    asyncio.run(main(parser.parse_args()))
