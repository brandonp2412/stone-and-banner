"""Play through real friend add, new lobby invitation and acceptance in two isolated browser profiles."""
import asyncio
import os
from pathlib import Path
from patchright.async_api import async_playwright

SITE = os.environ.get('STONE_TEST_URL', 'http://127.0.0.1:8768/')
OUT = Path(os.environ.get('STONE_TEST_SCREENSHOTS', '/tmp/stone-friend-screenshots'))

async def enable(page):
    placeholder = page.locator('flt-semantics-placeholder')
    await placeholder.wait_for(state='attached', timeout=30000)
    await placeholder.evaluate('el => el.click()', timeout=15000)

async def click(page, text, timeout=30000):
    await page.bring_to_front()
    await page.get_by_text(text, exact=True).click(timeout=timeout)

async def wait_text(page, text, timeout=30000):
    await page.bring_to_front()
    await page.wait_for_function("value => document.body.innerText.includes(value) || [...document.querySelectorAll('[aria-label]')].some(el => el.getAttribute('aria-label').includes(value))", arg=text, timeout=timeout)

async def save(page, name):
    await page.screenshot(path=str(OUT / (name + '.png')))

async def main():
    OUT.mkdir(parents=True, exist_ok=True)
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True, executable_path=os.environ.get('CHROMIUM_EXECUTABLE'), args=['--no-sandbox','--disable-dev-shm-usage'])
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
            await click(host,'Host / join multiplayer')
            await click(host,'Host game')
            await click(host,'Copy room invitation')
            link = await host.evaluate('navigator.clipboard.readText()')
            await guest.goto(link, wait_until='domcontentloaded')
            await enable(guest)
            await click(guest,'Join game')
            await wait_text(guest,'Connected to host')
            await wait_text(host,'Guest')
            await click(host,'Invite friends')
            await click(host,'Add friend')
            await wait_text(host,'In this lobby')
            await save(host,'01-added-friend')
            # Navigate back from Friends, then leave both old lobby instances.
            await host.get_by_role('button',name='Back',exact=True).click()
            await click(guest,'Back')
            await click(guest,'Leave room')
            await wait_text(guest,'Host / join multiplayer')
            await click(host,'Back')
            await click(host,'Leave room')
            await wait_text(host,'Host / join multiplayer')
            await click(host,'Host / join multiplayer')
            await click(host,'Host game')
            await wait_text(host,'Copy room invitation')
            await click(host,'Invite friends')
            await host.get_by_text('Invite',exact=True).wait_for()
            await host.wait_for_timeout(500)
            await save(host,'02-new-lobby-invite')
            await click(host,'Invite')
            await wait_text(host,'Invitation sent to Guest')
            await wait_text(guest,'Host invited you')
            await save(guest,'03-accept-invitation')
            await click(guest,'Join')
            await wait_text(guest,'Connected to host',60000)
            await save(guest,'04-joined-new-lobby')
            await wait_text(host,'In this lobby')
            await host.wait_for_timeout(500)
            await save(host,'05-friend-in-new-lobby')
            await host.get_by_role('button',name='Back',exact=True).click()
            await wait_text(host,'P2P room')
            await host.wait_for_timeout(500)
            await save(host,'06-host-lobby')
            print('PASS: added a real player, left both rooms, hosted a fresh lobby, invited and accepted without copying another link',flush=True)
            await click(host, 'Fill with bots')
            await click(host, 'Start with 1 bot opponent')
            for p in (host, guest):
                await wait_text(p, 'Realm map.')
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
            await wait_text(guest, 'Realm map.')
            await guest.wait_for_function(
                """() => ![...document.querySelectorAll('[aria-label]')].some(
                  el => /Reconnecting to your multiplayer room|Direct connection lost|Connection lost/.test(
                    el.getAttribute('aria-label')))"""
            )
            assert await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key) == session
            print('PASS: friend reconnected to the running match with the original seat', flush=True)
            await guest.evaluate('history.back()', isolated_context=False)
            await wait_text(guest, 'Leave multiplayer?')
            await click(guest, 'Stay in room')
            await wait_text(guest, 'Realm map.')
            print('PASS: browser Back asks before leaving the match', flush=True)

            await guest.reload(wait_until='domcontentloaded')
            await enable(guest)
            await wait_text(guest, 'Realm map.', timeout=60000)
            assert await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key) == session

            context = guest.context
            await guest.close()
            guest = await context.new_page()
            await guest.goto(SITE, wait_until='domcontentloaded')
            await enable(guest)
            assert await guest.evaluate('(key) => sessionStorage.getItem(key)', session_key) is None
            await click(guest, 'Reconnect to multiplayer')
            await wait_text(guest, 'Realm map.', timeout=60000)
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
