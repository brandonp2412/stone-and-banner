# Stone & Banner Privacy Policy

**Effective date:** 31 December 2026

Stone & Banner is a free and open-source turn-based strategy board game.

## Data collection

Stone & Banner does not sell personal data or use it for advertising or analytics. The app has no sign-in or account system, no advertising or analytics SDK, and no in-app purchases.

## Data stored on your device

The app keeps your settings, saved matches, match history, player name and friends list on your device. This information is used only to run the game and is not sent to the developer.

## Multiplayer

Local network (LAN) games connect directly to the other devices on your network.

For online (P2P) games, a Cloudflare Worker run by the developer passes a temporary room key and WebRTC connection details, which can include IP addresses, between the players so their devices can connect. Game messages then travel over an encrypted WebRTC connection between the players. When a direct connection is not possible, that encrypted connection may be relayed through a TURN server (Metered), and the app may contact Google's public STUN server to find its network address. The signalling service does not receive or keep game state.

Other players in a match see the player name you choose.

## Friends and invitations

Adding a friend creates a random friend key on your device. When you invite a friend who is offline, the invitation is held by the signalling service for up to 30 minutes and then deleted. In the web version, a backup of your profile can be stored by the service, encrypted in your browser with a key that only your device holds, and a link that moves your profile to another device works once and expires within 30 minutes. If you turn on notifications in the installed web app, the service keeps your browser's push subscription to deliver invitations.

## Android notification

On Android the app shows a notification while an online match keeps running in the background, so the connection to the other players stays open.

## Network access and external links

The app uses network access for multiplayer and may open external links, such as the source repository, in your browser. Any external site you choose to visit is governed by that site's own privacy practices.

## Children

Stone & Banner is a general-audience game and is not specifically directed at children under 13. The developer does not knowingly collect personal information from children.

## Changes

If the app's data practices change, this policy will be updated before those changes are released where required.

## Contact

For privacy questions, contact **brandon@presley.nz**.

Source code: https://github.com/brandonp2412/stone-and-banner
