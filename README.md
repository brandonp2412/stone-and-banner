# Stone & Banner

A turn-based strategy board game. Build, trade and defend your realm. First to 17 Renown wins.

[Play online](https://brandonp2412.github.io/stone-and-banner/) | [Download for Android, Linux and Windows](https://github.com/brandonp2412/stone-and-banner/releases)

Play offline against bots, pass and play, or play with friends over LAN or P2P. Matches are saved automatically.

<img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/01-board.png" alt="Board" width="190"> <img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/02-trade.png" alt="Trade" width="190"> <img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/03-realm.png" alt="Realm" width="190"> <img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/04-bot-setup.png" alt="Bot match setup" width="190">

<img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/05-build.png" alt="Building" width="190"> <img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/06-cards.png" alt="Cards" width="190"> <img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/07-multiplayer.png" alt="Multiplayer" width="190"> <img src="https://raw.githubusercontent.com/brandonp2412/stone-and-banner/readme-screenshots/08-results.png" alt="Results" width="190">

[View all screenshots — phone portrait and landscape, tablets and desktop](https://brandonp2412.github.io/stone-and-banner/screenshots/)

## Development

Android App Links use the [domain-level association](https://github.com/brandonp2412/brandonp2412.github.io/blob/main/.well-known/assetlinks.json). Keep its package name and release certificate fingerprint in sync with the Android signing configuration. Invite links retain their existing web fallback. Android 15+ applies the fragment-specific rules; earlier Android versions may also open the game homepage.

```sh
flutter pub get
flutter run -d chrome
flutter test
```

Pushes to `main` run formatting, lint, test checks, and screenshot captures. Successful runs publish the README images to the dedicated `readme-screenshots` branch without modifying `main`. To publish a release, push the version tag and manually run [Build releases](https://github.com/brandonp2412/stone-and-banner/actions/workflows/release.yml) with that tag. The workflow captures screenshots from the tagged web build, attaches them to the release, and publishes the same gallery to GitHub Pages alongside the game.
