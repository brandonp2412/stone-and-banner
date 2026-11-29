"""Play through real friend add, new lobby invitation and acceptance in two isolated browser profiles."""
import asyncio
import os
from pathlib import Path
from patchright.async_api import async_playwright
from browser_test_ids import click_id as click, enable_semantics as enable, wait_id, unique_id, wait_clipboard, test_id

SITE = os.environ.get('STONE_TEST_URL', 'http://127.0.0.1:8768/')
OUT = Path(os.environ.get('STONE_TEST_SCREENSHOTS', '/tmp/stone-friend-screenshots'))

async def save(page, name):
    await page.screenshot(path=str(OUT / (name + '.png')))

async def main():
    OUT.mkdir(parents=True, exist_ok=True)
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True, executable_path=os.environ.get('CHROMIUM_EXECUTABLE'), args=['--no-sandbox'] + (['--disable-features=LocalNetworkAccessChecks'] if SITE.startswith(('http://127.0.0.1:', 'http://localhost:')) else []))
        errors = []
        async def page():
            ctx = await browser.new_context(viewport={'width':390,'height':844},permissions=['clipboard-read','clipboard-write'])
            p = await ctx.new_page()
            await p.add_init_script("""
                window.testGuestChannels = [];
                window.RTCPeerConnection = class extends RTCPeerConnection {
                    constructor(...args) {
                        super(...args);
                        this.addEventListener('datachannel', event => {
                            window.testGuestChannels.push(event.channel);
                            const count = window.testGuestChannels.length;
                            event.channel.addEventListener('open', () => {
                                document.documentElement.dataset.testGuestChannel = count;
                            });
                        });
                    }
                };
            """)
            p.on('pageerror',lambda e: errors.append(str(e)))
            return p
        host, guest = await page(), await page()
        try:
            await host.goto(SITE, wait_until='domcontentloaded')
            await enable(host)
            await click(host,'home-multiplayer')
            await click(host,'p2p-host')
            await click(host,'p2p-copy-invite')
            link = await wait_clipboard(host, "value.includes('#p2p=')")
            await guest.goto(link, wait_until='domcontentloaded')
            await enable(guest)
            await click(guest,'p2p-join')
            await wait_id(guest,'p2p-connected')
            await wait_id(host,'lobby-connected-1')
            await click(host,'p2p-friends')
            add_id = await unique_id(host,'friend-add-')
            friend = add_id.removeprefix('friend-add-')
            await click(host,add_id)
            await wait_id(host,f'friend-joined-{friend}')
            await save(host,'01-added-friend')
            # Navigate back from Friends, then leave both old lobby instances.
            await click(host,'friends-back')
            await click(guest,'p2p-back')
            await click(guest,'p2p-confirm-leave')
            await wait_id(guest,'home-multiplayer')
            await click(host,'p2p-back')
            await click(host,'p2p-confirm-leave')
            await wait_id(host,'home-multiplayer')
            # Restart both clients, as an update does. The saved contact and
            # the recipient's original identity must still work together.
            for player in (host, guest):
                await player.reload(wait_until='domcontentloaded')
                await enable(player)
                await wait_id(player, 'home-multiplayer')
            await click(host,'home-multiplayer')
            await click(host,'p2p-host')
            await wait_id(host,'p2p-copy-invite')
            await click(host,'p2p-friends')
            await wait_id(host,f'friend-invite-{friend}')

            await save(host,'02-new-lobby-invite')
            await click(host,f'friend-invite-{friend}')
            await wait_id(host,f'friend-invite-sent-{friend}')
            await wait_id(guest,'friend-invite-join')
            await save(guest,'03-accept-invitation')
            await click(guest,'friend-invite-join')
            await wait_id(guest,'p2p-connected',60_000)
            await save(guest,'04-joined-new-lobby')
            await wait_id(host,f'friend-joined-{friend}')

            await save(host,'05-friend-in-new-lobby')
            await click(host,'friends-back')
            await wait_id(host,'p2p-copy-invite')

            await save(host,'06-host-lobby')
            print('PASS: added a real player, restarted both clients, hosted a fresh lobby, invited and accepted without copying another link',flush=True)
            await click(host, 'p2p-fill-bots')
            await wait_id(host,'lobby-bot-2')
            await click(host, 'p2p-start')
            for p in (host, guest):
                await wait_id(p, 'realm-map')
            session_key = 'stone-banner-guest-session-v1'
            session = await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key)
            assert session and '"name":"Guest"' in session
            channel_count = await guest.evaluate(
                'window.testGuestChannels.length', isolated_context=False,
            )
            await guest.evaluate(
                'window.testGuestChannels.at(-1).close()', isolated_context=False,
            )
            await guest.locator(
                f'html[data-test-guest-channel="{channel_count + 1}"]'
            ).wait_for(
                state='attached',
                timeout=60000,
            )
            await wait_id(guest, 'realm-map')
            await wait_id(guest, 'p2p-status-banner', state='hidden')
            await wait_id(guest, 'p2p-disconnected', state='hidden')
            assert await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key) == session
            print('PASS: friend reconnected to the running match with the original seat', flush=True)
            await guest.evaluate('history.back()', isolated_context=False)
            await wait_id(guest, 'p2p-stay')
            await click(guest, 'p2p-stay')
            await wait_id(guest, 'realm-map')
            print('PASS: browser Back asks before leaving the match', flush=True)

            await guest.reload(wait_until='domcontentloaded')
            await enable(guest)
            await wait_id(guest, 'realm-map', timeout=60_000)
            assert await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key) == session

            context = guest.context
            await guest.close()
            guest = await context.new_page()
            await guest.goto(SITE, wait_until='domcontentloaded')
            await enable(guest)
            assert await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key) is None
            await click(guest, 'home-reconnect')
            await wait_id(guest, 'realm-map', timeout=60_000)
            assert await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key) == session
            print('PASS: reload and fresh-tab recovery restored the original friend seat', flush=True)
            assert not errors, errors
        except Exception:
            for p,name in [(host,'failure-host'),(guest,'failure-guest')]:
                print(name, await p.evaluate('document.body.innerText'),flush=True)
                await save(p,name)
            raise
        finally:
            await browser.close()
if __name__ == '__main__':
    asyncio.run(main())
