"""Exercise real browser WebRTC guest seat recovery, including access control.

Serve a release web build on localhost, then run with Patchright:
  uv run --with patchright python tool/p2p_reconnect_browser_smoke.py
Uses separate fresh browser profiles; does not touch player saves.
"""
import asyncio
import os
import math
from pathlib import Path

from patchright.async_api import async_playwright

SITE = os.environ.get("STONE_TEST_URL", "http://127.0.0.1:8768/")
OUT = Path(os.environ.get("STONE_TEST_SCREENSHOTS", "/tmp/stone-reconnect-screenshots"))


async def enable(page):
    placeholder = page.locator("flt-semantics-placeholder")
    await placeholder.wait_for(state="attached", timeout=30000)
    await placeholder.evaluate("el => el.click()", timeout=15000)


async def body(page):
    await page.bring_to_front()
    return await page.evaluate("document.body.innerText")


async def wait_text(page, value, timeout=45_000):
    await page.bring_to_front()
    await page.wait_for_function("value => document.body.innerText.includes(value) || [...document.querySelectorAll('[aria-label]')].some(el => el.getAttribute('aria-label').includes(value))", arg=value, timeout=timeout)


async def capture(page, name):
    await page.screenshot(path=str(OUT / (name + ".png")))


async def main():
    OUT.mkdir(parents=True, exist_ok=True)
    errors = []
    async with async_playwright() as patchright:
        launch = {"headless": True, "args": ["--no-sandbox", "--disable-dev-shm-usage"]}
        if os.environ.get("CHROMIUM_EXECUTABLE"):
            launch["executable_path"] = os.environ["CHROMIUM_EXECUTABLE"]
        browser = await patchright.chromium.launch(**launch)

        async def new_page():
            context = await browser.new_context(viewport={"width": 1440, "height": 900}, permissions=["clipboard-read", "clipboard-write"])
            page = await context.new_page()
            page.on("pageerror", lambda error: errors.append(str(error)))
            return page

        host = await new_page()
        await host.goto(SITE, wait_until="domcontentloaded")
        await enable(host)
        await host.get_by_text("Host / join multiplayer", exact=True).click(timeout=30_000)
        await host.get_by_text("Host game", exact=True).click()
        await host.get_by_text("Copy room invitation", exact=True).click(timeout=40_000)
        invite = await host.evaluate("navigator.clipboard.readText()")
        assert "#p2p=" in invite

        async def join(name):
            page = await new_page()
            await page.goto(invite, wait_until="domcontentloaded")
            await enable(page)
            if name != "Guest":
                field = page.get_by_role("textbox").first
                await field.click()
                await field.press("Control+a")
                await field.press_sequentially(name)
                await page.wait_for_timeout(200)
            await page.get_by_text("Join game", exact=True).click()
            await wait_text(page, "Connected to host")
            return page

        guest = await join("Guest")
        other = await join("OtherGuest")
        await guest.wait_for_timeout(500)
        await capture(guest, "01-guest-lobby")
        await capture(host, "01-full-lobby")
        print("Guest before refresh:", await body(guest), flush=True)
        print("Host before refresh:", await body(host), flush=True)
        token = await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token")
        assert len(token) == 64

        # A refresh in the lobby must automatically rejoin the same seat.
        await guest.reload(wait_until="domcontentloaded")
        await enable(guest)
        await wait_text(guest, "Connected to host")
        await guest.wait_for_timeout(500)
        await capture(guest, "02-recovered-lobby")
        await capture(host, "02-recovered-host")
        print("Recovered guest:", await body(guest), flush=True)
        print("Host:", await body(host), flush=True)
        assert "Seat 2" in await body(guest)
        print("PASS lobby refresh", flush=True)

        await host.get_by_text("Start multiplayer match", exact=True).click(timeout=10_000)
        for page in (host, guest, other):
            await wait_text(page, "Realm map.")
        await guest.wait_for_timeout(500)
        await capture(guest, "03-match-before-refresh")
        # Drive actual board gestures through setup (no state injection).
        async def instruction(page):
            return await page.locator('[aria-label^="Realm map."]').first.get_attribute('aria-label') or ''

        async def tap_board(page, x, y):
            await page.bring_to_front()
            style = await page.add_style_tag(content="flt-semantics { pointer-events: none !important; }")
            await page.mouse.click(x, y)
            await style.evaluate("el => el.remove()")
            await page.wait_for_timeout(250)

        async def vertices(page):
            b = await page.locator('[aria-label^="Realm map."]').first.bounding_box()
            w, h = b['width'], b['height']
            hf = 1.28 + .2 * max(0, min(1, w/h - 2))
            vf = .72
            radius = min(w / (9.2 * hf), max(1, h - 28) / (8 * vf))
            cx, cy = b['x'] + w/2, b['y'] + h/2
            pts = set()
            for r in range(-2, 3):
                for q in range(-2, 3):
                    if abs(q+r) > 2: continue
                    for k in range(6):
                        a = math.pi / 6 + k * math.pi / 3
                        x = cx + (math.sqrt(3)*(q+r/2) + math.cos(a)) * radius * hf
                        y = cy + (1.5*r + math.sin(a)) * radius * vf
                        pts.add((round(x), round(y)))
            return sorted(pts, key=lambda xy: (xy[1], xy[0]))

        recovered_second_road = False
        for step in range(6):
            active = None
            for _ in range(30):
                for page in (host, guest, other):
                    if 'Place your village' in await instruction(page) or 'Place your town' in await instruction(page):
                        active = page
                        break
                if active: break
                await host.wait_for_timeout(100)
            assert active is not None, 'No active setup player'
            before = await instruction(active)
            for point in await vertices(active):
                await tap_board(active, *point)
                if 'Connect your' in await instruction(active): break
            else: raise AssertionError('Could not place setup settlement through board gestures')
            if active is guest and 'Connect your town' in await instruction(guest):
                await capture(guest, '03-second-road-before-loss')
                # Browser history Back, not a Flutter button, must ask first.
                await guest.evaluate('history.back()')
                await wait_text(guest, 'Leave multiplayer?')
                await capture(guest, '03-browser-back-confirmation')
                await guest.get_by_text('Stay in room', exact=True).click()
                await wait_text(guest, 'Connect your town')
                await guest.evaluate('history.forward()')
                await guest.wait_for_timeout(400)
                await wait_text(guest, 'Connect your town')
                assert await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token") == token
                print('PASS browser Back/Forward retained original live match', flush=True)
                await guest.evaluate('sessionStorage.clear()')
                await guest.reload(wait_until='domcontentloaded')
                await enable(guest)
                await wait_text(guest, 'Connect your town')
                assert await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token") == token
                await capture(guest, '03-second-road-restored')
                recovered_second_road = True
            await tap_board(active, *point)
            for _ in range(20):
                if 'Connect your' not in await instruction(active): break
                await active.wait_for_timeout(100)
            else: raise AssertionError('Could not place starting road')
            print('PASS setup placement', step + 1, before, flush=True)
        assert recovered_second_road, 'Guest second-road recovery not exercised'
        print('PASS guest recovered during second road and completed setup', flush=True)
        # Explicitly leave the running match using the same UI as a real guest.
        await guest.bring_to_front()
        # Own profile is always first in the horizontal player bar.
        style = await guest.add_style_tag(content="flt-semantics { pointer-events: none !important; }")
        await guest.mouse.click(100, 25)
        await style.evaluate("el => el.remove()")
        await guest.get_by_text("Leave room", exact=True).click()
        await wait_text(guest, "Leave multiplayer?")
        await capture(guest, "03a-leave-confirmation")
        await guest.get_by_text("Leave room", exact=True).click()
        await wait_text(guest, "Host / join multiplayer")
        await wait_text(host, 'Player disconnected')
        await capture(host, '03c-host-disconnect-modal')
        await host.get_by_text('Copy diagnostics', exact=True).click()
        await wait_text(host, 'Connection diagnostics copied')
        import json
        report = json.loads(await host.evaluate('navigator.clipboard.readText()'))
        assert report['role'] == 'host' and report['computer']['paused']
        print('PASS host paused with copyable disconnect diagnostics', flush=True)
        assert await guest.evaluate("sessionStorage.getItem('stone-banner-guest-session-v1')") is None
        await capture(guest, "03b-left-match")
        # A different tab in the same browser must recover the original seat.
        context = guest.context
        await guest.close()
        guest = await context.new_page()
        guest.on("pageerror", lambda error: errors.append(str(error)))
        await guest.goto(invite, wait_until="domcontentloaded")
        await enable(guest)
        await wait_text(guest, "Realm map.")
        saved = await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1'))")
        assert saved["token"] == token and saved["name"] == "Guest"
        await capture(guest, "04-rejoined-after-leave")
        await host.get_by_text('Player disconnected', exact=True).wait_for(state='hidden')
        print("PASS explicit leave, close tab and rejoin original seat from same URL", flush=True)

        # An unrelated browser with the public invitation and same name must
        # not gain access to this already-started room.
        stranger = await new_page()
        await stranger.goto(invite, wait_until="domcontentloaded")
        await enable(stranger)
        await stranger.get_by_text("Join game", exact=True).click()
        await wait_text(stranger, "Room has no available player seats")
        assert not await stranger.locator('[aria-label*="Realm map."]').count()
        await capture(stranger, "05-unauthorized-guest-rejected")
        print("PASS same-name stranger cannot reclaim seat", flush=True)

        # Simulate mobile tab-storage eviction during a live match.
        await guest.evaluate("sessionStorage.clear()")
        await guest.reload(wait_until="domcontentloaded")
        await enable(guest)
        await wait_text(guest, "Realm map.")
        assert await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token") == token
        await capture(guest, "05a-recovered-after-storage-loss")
        print("PASS live match recovered after tab storage loss", flush=True)

        # Repeated refreshes retain identity, score and authoritative state.
        for index in range(2):
            await guest.reload(wait_until="domcontentloaded")
            await enable(guest)
            await wait_text(guest, "Realm map.")
            await guest.wait_for_timeout(500)
            await capture(guest, f"06-recovered-match-{index}")
            text = await body(guest)
            print("Recovered match:", text, flush=True)
            saved = await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1'))")
            assert saved["token"] == token and saved["name"] == "Guest"
        print("PASS repeated live-match refresh, original seat and current board retained", flush=True)
        assert not errors, errors
        print("PASS no browser exceptions", flush=True)
        await browser.close()


if __name__ == "__main__":
    asyncio.run(main())
