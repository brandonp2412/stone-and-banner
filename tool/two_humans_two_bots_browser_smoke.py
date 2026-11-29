"""Local browser E2E: host + guest + two bots launch a real WebRTC match."""
import asyncio
import os
import signal
import subprocess
import time
import urllib.request
import urllib.error

from patchright.async_api import async_playwright
from browser_test_ids import click_id, enable_semantics, test_id, wait_id, wait_clipboard

ROOT='/home/brandon/stone-and-banner'
SITE=os.environ.get('STONE_TEST_URL','http://127.0.0.1:8766/')
BROWSER=os.environ.get('CHROMIUM_EXECUTABLE')

async def run():
    async with async_playwright() as p:
        browser=await p.chromium.launch(headless=True,executable_path=BROWSER,args=['--no-sandbox','--disable-dev-shm-usage'])
        hc=await browser.new_context(viewport={'width':1280,'height':800},permissions=['clipboard-read','clipboard-write'])
        host=await hc.new_page()
        await host.goto(SITE,timeout=25000)
        await enable_semantics(host)
        await click_id(host,'home-multiplayer')
        await click_id(host,'p2p-seats-4')
        await click_id(host,'p2p-host')
        await wait_id(host,'p2p-copy-invite')
        await click_id(host,'p2p-copy-invite')
        invite=await wait_clipboard(host, "value.includes('#p2p=')")
        assert invite.startswith(SITE+'#p2p=')
        gc=await browser.new_context(viewport={'width':1280,'height':800})
        guest=await gc.new_page()
        await guest.goto(invite,timeout=25000)
        await enable_semantics(guest)
        field = test_id(guest, 'p2p-name')
        await field.click()
        await field.press('ControlOrMeta+A')
        await field.press_sequentially('HumanGuest')
        await field.press('Tab')
        await click_id(guest,'p2p-join')
        await wait_id(guest,'p2p-connected',timeout=60_000)
        await wait_id(host,'lobby-connected-1')
        await click_id(host,'p2p-fill-bots')
        await wait_id(host,'lobby-bot-2')
        await wait_id(host,'lobby-bot-3')
        body=await host.locator('body').inner_text()
        print('HOST LOBBY',body[-2300:],flush=True)
        assert await test_id(host,'lobby-bot-2').count() == 1
        assert await test_id(host,'lobby-bot-3').count() == 1
        assert 'HumanGuest' in await test_id(host,'lobby-human-1').inner_text()
        await host.screenshot(path='/tmp/stone-two-human-two-bots-lobby.png')
        await click_id(host,'p2p-start')
        for page in (host,guest):
            await wait_id(page,'realm-map')
        after=await host.locator('body').inner_text()
        gtext=await guest.locator('body').inner_text()
        print('HOST MATCH',after[:1500],flush=True)
        print('GUEST MATCH',gtext[:1300],flush=True)
        assert await test_id(host,'realm-map').count() == 1
        assert await test_id(guest,'realm-map').count() == 1
        assert 'Resume computer' not in after
        assert 'Resume computer' not in gtext
        await host.screenshot(path='/tmp/stone-two-human-two-bots-host-match.png')
        await guest.screenshot(path='/tmp/stone-two-human-two-bots-guest-match.png')
        await browser.close()
        print('PASS 2 humans 2 bots: lobby, encrypted WebRTC, start, no resume button',flush=True)

if __name__ == '__main__' and os.environ.get('STONE_EXTERNAL_WORKER'):
    asyncio.run(run())
elif __name__ == '__main__':
    srv=subprocess.Popen(['npx','wrangler','dev','--config','wrangler.signalling.jsonc','--port','8799','--ip','127.0.0.1','--local','--inspector-port','0'],
        cwd=ROOT,stdout=open('/tmp/stone-two-human-worker.log','w'),stderr=subprocess.STDOUT,start_new_session=True)
    try:
        deadline = time.monotonic() + 30
        while True:
            if srv.poll() is not None:
                raise RuntimeError("Signalling worker exited")
            try:
                urllib.request.urlopen("http://127.0.0.1:8799/", timeout=1)
                break
            except urllib.error.HTTPError:
                break  # Any HTTP response proves the local worker is ready.
            except OSError:
                if time.monotonic() >= deadline:
                    raise
                time.sleep(.1)
        asyncio.run(run())
    finally:
        if srv.poll() is None:os.killpg(srv.pid,signal.SIGTERM)
