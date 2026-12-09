"""Build the light-mode launcher icon from assets/art/stone_banner_crest.jpg.

Keys out the night sky, sets the crest on parchment, and writes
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

# parchment background: warm radial gradient
yy,xx = np.mgrid[0:W,0:W]
d = np.sqrt((xx-W*0.55)**2+(yy-W*0.38)**2)/(W*0.75)
c0 = np.array([255,250,240]); c1 = np.array([242,233,214])
t = np.clip(d,0,1)[...,None]**1.4
bgimg = (c0*(1-t)+c1*t)
# faint warm halo behind the banner/stone
halo = np.exp(-(((xx-W*0.52)**2+(yy-W*0.45)**2)/(2*(W*0.28)**2)))[...,None]
bgimg = bgimg*(1-0.25*halo) + np.array([255,236,196])*0.25*halo
back = Image.fromarray(bgimg.clip(0,255).astype('uint8'))

# soft ground shadow under the rocks
sh = Image.new('L', src.size, 0)
ImageDraw.Draw(sh).ellipse((60,565,580,615), fill=40)
sh = sh.filter(ImageFilter.GaussianBlur(16))

# lift the foreground slightly so it sits on parchment: reduce blue cast
fg = a.copy()
gray = (0.3*fg[...,0]+0.59*fg[...,1]+0.11*fg[...,2])[...,None]
stone = np.stack([gray[...,0]*1.02, gray[...,0]*0.99, gray[...,0]*0.94],-1)  # warm neutral stone
w = np.clip(bg*1.3,0,1)[...,None]
fg = fg*(1-w) + stone*w
fgimg = Image.fromarray(fg.clip(0,255).astype('uint8'))
# crest + shadow on a transparent layer, shrunk so the launcher mask keeps some margin
layer = Image.new('RGBA', src.size, (0, 0, 0, 0))
layer = Image.composite(Image.new('RGBA', src.size, (150, 125, 95, 255)), layer, sh)
layer = Image.composite(fgimg.convert('RGBA'), layer, mask)
SCALE = 0.84
size = round(W * SCALE)
layer = layer.resize((size, size), Image.LANCZOS)
cx, cy = 321, 331  # centre of the crest's bounding box in the source
out = back.copy()
out.paste(layer, (round(W / 2 - cx * SCALE), round(W / 2 - cy * SCALE)), layer)
out.save('assets/art/stone_banner_crest_light.png')
RES = 'android/app/src/main/res'
for n, s in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    out.resize((s, s), Image.LANCZOS).save(f'{RES}/mipmap-{n}/ic_launcher.png', optimize=True)
