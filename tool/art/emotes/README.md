# Emote source artwork

Original Stone & Banner faces and Hurry Up preserve the existing expressions; the purple devil matches its prior Linux appearance. Wave, clap and handshake are unmodified Noto Emoji SVGs from [Google Noto Emoji](https://github.com/googlefonts/noto-emoji/tree/main/2D/svg) (upstream README identifies image resources as Apache 2.0; its repository LICENSE contains OFL 1.1, so both notices are retained).

Run `python3 tool/art/build_emotes.py` to regenerate the bundled transparent PNGs from these SVGs using librsvg. Multiple resolutions prevent runtime path rasterization and excessive minification in the native renderer.
