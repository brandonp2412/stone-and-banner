"""Build the light-mode launcher icon from tool/art/light_launcher_icon.svg.

The SVG is a flat redraw of the crest (standing stone, spear and amber
banner on parchment) with no gradients or shadows, so it stays crisp at
launcher sizes. Writes assets/art/stone_banner_crest_light.png plus the
default mipmap icons; the dark icon lives in mipmap-night-*.
Run from the repo root. Requires rsvg-convert.
"""
import subprocess

SVG = 'tool/art/light_launcher_icon.svg'
RES = 'android/app/src/main/res'


def render(size, out):
    subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size), '-b', '#f6ecd8', SVG, '-o', out], check=True)


render(640, 'assets/art/stone_banner_crest_light.png')
for n, s in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    render(s, f'{RES}/mipmap-{n}/ic_launcher.png')
