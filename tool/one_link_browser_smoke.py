import asyncio
import os
import signal
import subprocess
import time
import urllib.request

from patchright.async_api import async_playwright
from browser_test_ids import click_id, enable_semantics, test_id, wait_id, wait_clipboard

ROOT = "/home/brandon/stone-and-banner"
SITE = os.environ.get("STONE_TEST_URL", "http://127.0.0.1:8766/")
WORKER = "ws://127.0.0.1:8799/signal/"
BROWSER = os.environ.get("CHROMIUM_EXECUTABLE")

async def main():
    async with async_playwright() as p:
        browser = await p.chromium.launch(headless=True, executable_path=BROWSER, args=["--no-sandbox"])
        ctx = await browser.new_context(viewport={"width":1280,"height":800}, permissions=["clipboard-read","clipboard-write"])
        host = await ctx.new_page()
        host.on("pageerror", lambda e: print("HOST PAGE ERROR",e,flush=True))
        await host.goto(SITE, timeout=20000)
        await enable_semantics(host)
        await click_id(host, "home-multiplayer")
        print("SETUP:", (await host.locator("body").inner_text())[:1500],flush=True)
        await click_id(host, "p2p-host")
        try:
            await wait_id(host, "p2p-copy-invite", timeout=30_000)
        except Exception:
            print("HOST FAILED:",(await host.locator("body").inner_text())[:2000],flush=True)
            await host.screenshot(path="/tmp/stone-one-link-host-failed.png")
            raise
        await host.screenshot(path="/tmp/stone-one-link-host.png")
        print("HOST:",(await host.locator("body").inner_text())[:2500],flush=True)
        await click_id(host, "p2p-copy-invite")
        invite = await wait_clipboard(host, "value.includes('#p2p=')")
        print("INVITE:",invite[:85],"length",len(invite),flush=True)
        assert invite.startswith(SITE + "#p2p=")

        guest_ctx = await browser.new_context(viewport={"width":1280,"height":800})
        guest = await guest_ctx.new_page()
        guest.on("pageerror", lambda e: print("GUEST PAGE ERROR",e,flush=True))
        await guest.goto(invite, timeout=20000)
        await enable_semantics(guest)
        print("GUEST BEFORE:",(await guest.locator("body").inner_text())[:1300],flush=True)
        await click_id(guest, "p2p-join")
        try:
            await wait_id(guest, "p2p-connected", timeout=65_000)
            # Open the exact SAME link in a second independent browser profile.
            guest2_ctx = await browser.new_context(viewport={"width":1280,"height":800})
            guest2 = await guest2_ctx.new_page()
            await guest2.goto(invite, timeout=20000)
            await enable_semantics(guest2)
            field = test_id(guest2, "p2p-name")
            await field.click()
            await field.press("ControlOrMeta+A")
            await field.press_sequentially("Bob",delay=90)
            await field.press("Tab")
            await click_id(guest2, "p2p-join")
            try:
                await wait_id(guest2, "p2p-connected", timeout=65_000)
            except Exception:
                print("GUEST2 FAILURE BODY:",(await guest2.locator("body").inner_text())[:3000],flush=True)
                print("HOST FAILURE BODY:",(await host.locator("body").inner_text())[:3000],flush=True)
                await guest2.screenshot(path="/tmp/stone-one-link-guest2-failed.png")
                raise
            await host.bring_to_front()
            await wait_id(host, "lobby-connected-2")
            print("HOST PLAYERS:",(await host.locator("body").inner_text())[:1500],flush=True)
            assert "Bob" in await test_id(host, "lobby-human-2").inner_text()
            await host.screenshot(path="/tmp/stone-one-link-host-two-guests.png")
            await guest2.screenshot(path="/tmp/stone-one-link-guest2.png")
            await click_id(host, "p2p-start")
            for page in (host, guest, guest2):
                await wait_id(page, "realm-map")
            print("GUEST AFTER:",(await guest.locator("body").inner_text())[:1300],flush=True)
            print("HOST AFTER:",(await host.locator("body").inner_text())[:2000],flush=True)
            print("PASS: same reusable link connects two guests; host can start",flush=True)
        finally:
            await guest.screenshot(path="/tmp/stone-one-link-guest.png")
            await host.screenshot(path="/tmp/stone-one-link-host-after.png")
        await browser.close()

if __name__ == "__main__" and os.environ.get("STONE_EXTERNAL_WORKER"):
    asyncio.run(main())
elif __name__ == "__main__":
    worker = subprocess.Popen(
        ["npx","--yes","wrangler","dev","--config","wrangler.signalling.jsonc",
         "--port","8799","--ip","127.0.0.1","--local","--inspector-port","0"],
        cwd=ROOT,stdout=open("/tmp/stone-signal-worker.log","w"),stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    try:
        for _ in range(100):
            try:
                urllib.request.urlopen("http://127.0.0.1:8799/", timeout=1)
                break
            except urllib.error.HTTPError:
                break  # HTTP response proves the local worker is listening.
            except OSError:
                if worker.poll() is not None: raise RuntimeError("Worker exited")
                time.sleep(.1)
        else: raise RuntimeError("Worker did not start")
        asyncio.run(main())
    finally:
        if worker.poll() is None:
            os.killpg(worker.pid,signal.SIGTERM)
