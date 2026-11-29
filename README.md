# Stone & Banner

A turn-based strategy board game. Build, trade and defend your realm. First to 15 Renown wins.

[Play online](https://brandonp2412.github.io/stone-and-banner/) | [Download for Android, Linux and Windows](https://github.com/brandonp2412/stone-and-banner/releases)

Play offline against bots, pass and play, or play with friends over LAN or P2P. Matches are saved automatically.

![Gameplay](https://brandonp2412.github.io/stone-and-banner/screenshots/dark/tenInchScreenshots/01-board.png)

<img src="https://brandonp2412.github.io/stone-and-banner/screenshots/dark/phoneScreenshots/01-board.png" alt="Board" width="230"> <img src="https://brandonp2412.github.io/stone-and-banner/screenshots/dark/phoneScreenshots/02-trade.png" alt="Trade" width="230"> <img src="https://brandonp2412.github.io/stone-and-banner/screenshots/dark/phoneScreenshots/03-realm.png" alt="Realm" width="230">

[View all screenshots — phone portrait and landscape, tablets and desktop](https://brandonp2412.github.io/stone-and-banner/screenshots/)

## Development

```sh
flutter pub get
flutter run -d chrome
flutter test
```

Pushes to `main` run formatting, lint, and test checks. To publish a release, push the version tag and manually run [Build releases](https://github.com/brandonp2412/stone-and-banner/actions/workflows/release.yml) with that tag. The workflow captures screenshots from the tagged web build, attaches them to the release, and publishes the same gallery to GitHub Pages alongside the game.
