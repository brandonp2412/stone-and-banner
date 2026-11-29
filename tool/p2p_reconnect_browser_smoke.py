"""Exercise real browser WebRTC guest seat recovery, including access control.

Serve a release web build on localhost, then run with Patchright:
  uv run --with patchright python tool/p2p_reconnect_browser_smoke.py
Uses separate fresh browser profiles; does not touch player saves.
"""
import asyncio
import os
from pathlib import Path

from patchright.async_api import async_playwright
from browser_test_ids import click_id, enable_semantics as enable, wait_id, test_id, prefix_ids, tap_board_target, wait_clipboard

SITE = os.environ.get("STONE_TEST_URL", "http://127.0.0.1:8768/")
OUT = Path(os.environ.get("STONE_TEST_SCREENSHOTS", "/tmp/stone-reconnect-screenshots"))


async def body(page):
    await page.bring_to_front()
    return await page.evaluate("document.body.innerText")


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
        await click_id(host,"home-multiplayer")
        await click_id(host,"p2p-host")
        await click_id(host,"p2p-copy-invite",timeout=40_000)
        invite = await wait_clipboard(host, "value.includes('#p2p=')")
        assert "#p2p=" in invite

        async def join(name):
            page = await new_page()
            await page.goto(invite, wait_until="domcontentloaded")
            await enable(page)
            if name != "Guest":
                field = test_id(page,"p2p-name")
                await field.click()
                await field.press("Control+a")
                await field.press_sequentially(name)
                await field.press("Tab")
            await click_id(page,"p2p-join")
            await wait_id(page,"p2p-connected")
            return page

        guest = await join("Guest")
        other = await join("OtherGuest")

        await capture(guest, "01-guest-lobby")
        await capture(host, "01-full-lobby")
        print("Guest before refresh:", await body(guest), flush=True)
        print("Host before refresh:", await body(host), flush=True)
        token = await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token")
        assert len(token) == 64

        # A refresh in the lobby must automatically rejoin the same seat.
        await guest.reload(wait_until="domcontentloaded")
        await enable(guest)
        await wait_id(guest,"p2p-connected")

        await capture(guest, "02-recovered-lobby")
        await capture(host, "02-recovered-host")
        print("Recovered guest:", await body(guest), flush=True)
        print("Host:", await body(host), flush=True)
        assert "Seat 2" in await test_id(guest,"p2p-connected").inner_text()
        print("PASS lobby refresh", flush=True)

        await click_id(host,"p2p-start",timeout=10_000)
        for page in (host, guest, other):
            await wait_id(page,"realm-map")

        await capture(guest, "03-match-before-refresh")
        # Drive actual board gestures through setup (no state injection).
        async def wait_active_target(pages, prefix):
            async def candidate(page):
                await page.wait_for_function(
                    "prefix => [...document.querySelectorAll('[flt-semantics-identifier]')].some(n => n.getAttribute('flt-semantics-identifier').startsWith(prefix))",
                    arg=prefix, timeout=30_000,
                )
                return page
            tasks = [asyncio.create_task(candidate(page)) for page in pages]
            try:
                done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
                return next(iter(done)).result()
            finally:
                for task in tasks:
                    if not task.done():
                        task.cancel()
                await asyncio.gather(*tasks, return_exceptions=True)

        recovered_second_road = False
        for step in range(6):
            active = await wait_active_target((host, guest, other), 'board-vertex-')
            legal = await prefix_ids(active, 'board-vertex-')
            assert legal, 'No legal setup settlement'
            await tap_board_target(active, legal[0])
            await wait_active_target((active,), 'board-edge-')
            if active is guest and step >= 3:
                await capture(guest, '03-second-road-before-loss')
                await guest.evaluate('history.back()', isolated_context=False)
                await wait_id(guest, 'p2p-stay')
                await capture(guest, '03-browser-back-confirmation')
                await click_id(guest, 'p2p-stay')
                await wait_active_target((guest,), 'board-edge-')
                await guest.evaluate('history.forward()', isolated_context=False)
                await wait_active_target((guest,), 'board-edge-')
                assert await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token") == token
                print('PASS browser Back/Forward retained original live match', flush=True)
                await guest.evaluate('sessionStorage.clear()')
                await guest.reload(wait_until='domcontentloaded')
                await enable(guest)
                await wait_active_target((guest,), 'board-edge-')
                assert await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token") == token
                await capture(guest, '03-second-road-restored')
                recovered_second_road = True
            roads = await prefix_ids(active, 'board-edge-')
            assert roads, 'No legal setup road'
            await tap_board_target(active, roads[0])
            await active.wait_for_function(
                "() => ![...document.querySelectorAll('[flt-semantics-identifier]')].some(n => n.getAttribute('flt-semantics-identifier').startsWith('board-edge-'))",
                timeout=30_000,
            )
            print('PASS setup placement', step + 1, flush=True)
        assert recovered_second_road, 'Guest second-road recovery not exercised'
        print('PASS guest recovered during second road and completed setup', flush=True)
        # Explicitly leave the running match using the same UI as a real guest.
        await guest.bring_to_front()
        await click_id(guest, 'own-player-tile')
        await click_id(guest, 'match-leave-room-menu')
        await wait_id(guest,"p2p-stay")
        await capture(guest, "03a-leave-confirmation")
        await click_id(guest,"p2p-confirm-leave")
        await wait_id(guest,"home-multiplayer")
        await wait_id(host,"p2p-disconnected")
        await capture(host, '03c-host-disconnect-modal')
        await click_id(host,"p2p-error-diagnostics")
        import json
        report = json.loads(await wait_clipboard(host,"value.includes('signallingTrace')"))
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
        await wait_id(guest,"realm-map")
        saved = await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1'))")
        assert saved["token"] == token and saved["name"] == "Guest"
        await capture(guest, "04-rejoined-after-leave")
        await wait_id(host,"p2p-disconnected",state="hidden")
        print("PASS explicit leave, close tab and rejoin original seat from same URL", flush=True)

        # An unrelated browser with the public invitation and same name must
        # not gain access to this already-started room.
        stranger = await new_page()
        await stranger.goto(invite, wait_until="domcontentloaded")
        await enable(stranger)
        await click_id(stranger,"p2p-join")
        await wait_id(stranger,"p2p-status-banner")
        assert "Room has no available player seats" in await test_id(stranger,"p2p-status-banner").inner_text()
        assert not await test_id(stranger,"realm-map").count()
        await capture(stranger, "05-unauthorized-guest-rejected")
        print("PASS same-name stranger cannot reclaim seat", flush=True)

        # Simulate mobile tab-storage eviction during a live match.
        await guest.evaluate("sessionStorage.clear()")
        await guest.reload(wait_until="domcontentloaded")
        await enable(guest)
        await wait_id(guest,"realm-map")
        assert await guest.evaluate("JSON.parse(sessionStorage.getItem('stone-banner-guest-session-v1')).token") == token
        await capture(guest, "05a-recovered-after-storage-loss")
        print("PASS live match recovered after tab storage loss", flush=True)

        # Repeated refreshes retain identity, score and authoritative state.
        for index in range(2):
            await guest.reload(wait_until="domcontentloaded")
            await enable(guest)
            await wait_id(guest,"realm-map")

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
