"""Stable Flutter web test locators, independent of accessibility labels."""

IDENTIFIER = "flt-semantics-identifier"


def test_id(page, identifier):
    return page.locator(f'[{IDENTIFIER}="{identifier}"]')


def test_id_prefix(page, prefix):
    return page.locator(f'[{IDENTIFIER}^="{prefix}"]')


async def enable_semantics(page):
    placeholder = page.locator("flt-semantics-placeholder")
    await placeholder.wait_for(state="attached", timeout=30_000)
    await placeholder.evaluate("el => el.click()", timeout=15_000)


async def wait_id(page, identifier, timeout=30_000, state="visible"):
    await page.bring_to_front()
    await test_id(page, identifier).wait_for(state=state, timeout=timeout)


async def click_id(page, identifier, timeout=30_000):
    await page.bring_to_front()
    await test_id(page, identifier).click(timeout=timeout)


async def prefix_ids(page, prefix):
    return sorted(await test_id_prefix(page, prefix).evaluate_all(
        f"nodes => nodes.map(node => node.getAttribute('{IDENTIFIER}'))"
    ))


async def unique_id(page, prefix, timeout=30_000):
    """Find a domain identity when the scenario guarantees exactly one match."""
    await page.bring_to_front()
    await page.wait_for_function(
        f"prefix => document.querySelectorAll('[{IDENTIFIER}^=\"' + prefix + '\"]').length === 1",
        arg=prefix, timeout=timeout,
    )
    identifiers = await prefix_ids(page, prefix)
    assert len(identifiers) == 1, identifiers
    return identifiers[0]


async def wait_clipboard(page, predicate, timeout=30_000):
    """Wait for the actual asynchronous Clipboard API write, not an animation."""
    await page.bring_to_front()
    await page.wait_for_function(
        f"async () => {{ try {{ const value = await navigator.clipboard.readText(); return ({predicate}); }} catch (_) {{ return false; }} }}",
        timeout=timeout,
    )
    return await page.evaluate("navigator.clipboard.readText()")


async def tap_board_target(page, identifier):
    """Use the actual pointer at a domain target, not a semantic onTap shortcut."""
    await page.bring_to_front()
    target = test_id(page, identifier)
    await target.wait_for()
    bounds = await target.bounding_box()
    assert bounds, identifier
    style = await page.add_style_tag(
        content="flt-semantics { pointer-events: none !important; }"
    )
    try:
        await page.mouse.click(
            bounds["x"] + bounds["width"] / 2,
            bounds["y"] + bounds["height"] / 2,
        )
    finally:
        await style.evaluate("el => el.remove()")
