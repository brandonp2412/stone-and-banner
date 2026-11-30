"""Build emote PNGs from retained SVG sources (requires rsvg-convert)."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / 'tool/art/emotes'
DEST = ROOT / 'assets/icons/emotes'
SIZES = (24, 48, 96, 192, 384)


def main():
    DEST.mkdir(parents=True, exist_ok=True)
    for source in sorted(SOURCES.glob('*.svg')):
        for height in SIZES:
            width = round(height * 1.35) if source.stem == 'hurry-up' else height
            subprocess.run([
                'rsvg-convert', '-w', str(width), '-h', str(height),
                '-o', str(DEST / f'{source.stem}-{height}.png'), str(source),
            ], check=True)
    (DEST / 'NOTO-LICENSE.txt').write_bytes((SOURCES / 'NOTO-LICENSE').read_bytes())
    (DEST / 'APACHE-2.0.txt').write_bytes((SOURCES / 'APACHE-2.0.txt').read_bytes())


if __name__ == '__main__':
    main()
