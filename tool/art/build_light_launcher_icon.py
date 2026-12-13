"""Build the light-mode launcher icon from assets/art/stone_banner_crest.jpg.

Keys out the night sky, lifts the painted shading so the crest reads\nlighter, sets it on flat parchment, and writes
assets/art/stone_banner_crest_light.png plus the default mipmap icons.
The dark icon lives in mipmap-night-*. Run from the repo root.
"""
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import numpy as np
src = Image.open('assets/art/stone_banner_crest.jpg').convert('RGB')
W = src.width
a = np.asarray(src).astype(float)
r,g,b = a[...,0],a[...,1],a[...,2]
lum = 0.3*r+0.59*g+0.11*b
bg = np.clip((b-r-6)/18,0,1)*np.clip((110-lum)/40,0,1)
key = Image.fromarray(((1-bg)*255).astype('uint8'))
# manual silhouette for stone + rocks (stone faces are blue-lit, so the key alone misses them)
poly = [(255,95),(285,60),(305,57),(335,105),(352,190),(358,250),(362,300),(385,390),(405,460),(412,498),
        (440,505),(470,530),(500,545),(550,568),(585,580),(588,592),(32,592),(40,570),(80,535),(118,500),
        (130,480),(165,468),(175,420),(195,330),(210,290),(215,200),(240,140)]
m = Image.new('L', src.size, 0)
ImageDraw.Draw(m).polygon(poly, fill=255)
m = m.filter(ImageFilter.GaussianBlur(1.5))
mask = ImageChops.lighter(key, m)
# clean: drop isolated specks, soften edges
mask = mask.filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(1.0))
# fade the bottom edge of the rocks
fade = np.ones((W,W)); ys = np.arange(W)
fade *= np.clip((598-ys)/45,0,1)[:,None]**1.5
mask = Image.fromarray((np.asarray(mask)*fade).astype('uint8'))

import os
GAMMA = float(os.environ.get('GAMMA', '0.6'))  # <1 lifts the painted shadows
# flat parchment: no gradient, halo or ground shadow
back = Image.new('RGB', src.size, (248, 241, 226))

# warm the blue-lit stone to a neutral grey
fg = a.copy()
gray = (0.3*fg[...,0]+0.59*fg[...,1]+0.11*fg[...,2])[...,None]
stone = np.stack([gray[...,0]*1.02, gray[...,0]*0.99, gray[...,0]*0.94],-1)
w = np.clip(bg*1.3,0,1)[...,None]
fg = fg*(1-w) + stone*w
# lift the shading: brighten dark tones and flatten contrast, sparing the saturated gold
L = (0.3*fg[...,0]+0.59*fg[...,1]+0.11*fg[...,2])
lifted = 255*(L/255)**GAMMA
lifted = lifted*0.8 + 150*0.2
mx = fg.max(-1); mn = fg.min(-1)
sat = np.where(mx > 0, (mx-mn)/np.maximum(mx, 1), 0)
keep = np.clip((sat-0.25)/0.35, 0, 1)
ratio = (lifted/np.maximum(L, 1))[...,None]
fg = fg*keep[...,None] + fg*ratio*(1-keep[...,None])
fgimg = Image.fromarray(fg.clip(0,255).astype('uint8'))

layer = Image.new('RGBA', src.size, (0, 0, 0, 0))
layer = Image.composite(fgimg.convert('RGBA'), layer, mask)
SCALE = 0.84
size = round(W * SCALE)
layer = layer.resize((size, size), Image.LANCZOS)
cx, cy = 321, 331  # centre of the crest's bounding box in the source
out = back.copy()
out.paste(layer, (round(W / 2 - cx * SCALE), round(W / 2 - cy * SCALE)), layer)
if os.environ.get('OUT'):
    out.save(os.environ['OUT'])
else:
    out.save('assets/art/stone_banner_crest_light.png')
    RES = 'android/app/src/main/res'
    for n, s in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
        out.resize((s, s), Image.LANCZOS).save(f'{RES}/mipmap-{n}/ic_launcher.png', optimize=True)
