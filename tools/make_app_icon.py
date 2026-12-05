import math, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 2048
def lerp(a, b, t): return tuple(int(a[i] + (b[i]-a[i])*t) for i in range(3))

# Background: diagonal gradient, night sky to deep blue.
top = (6, 16, 44); bottom = (16, 78, 170)
bg = Image.new('RGB', (S, S))
px = bg.load()
for y in range(S):
    for x in range(0, S):
        t = (x*0.35 + y*0.65) / S
        px[x, y] = lerp(top, bottom, min(1, max(0, t)))
img = bg.convert('RGBA')

def overlay(layer):
    global img
    img = Image.alpha_composite(img, layer)

# Soft glow top-right where the plane flies.
glow = Image.new('RGBA', (S, S), (0,0,0,0))
g = ImageDraw.Draw(glow)
cx, cy = int(S*0.70), int(S*0.30)
for r in range(900, 0, -12):
    a = int(70 * (1 - r/900)**2)
    g.ellipse([cx-r, cy-r, cx+r, cy+r], fill=(120, 190, 255, a))
overlay(glow)

# Radar rings around the airport at bottom-left.
ox, oy = int(S*0.27), int(S*0.74)
rings = Image.new('RGBA', (S, S), (0,0,0,0))
rd = ImageDraw.Draw(rings)
for i, r in enumerate([220, 420, 640, 880, 1140]):
    a = int(70 - i*11)
    rd.ellipse([ox-r, oy-r, ox+r, oy+r], outline=(170, 215, 255, a), width=10)
overlay(rings)

# Radar sweep wedge.
sweep = Image.new('RGBA', (S, S), (0,0,0,0))
sd = ImageDraw.Draw(sweep)
for k in range(40):
    a = int(55 * (k/40))
    sd.pieslice([ox-1140, oy-1140, ox+1140, oy+1140], start=-80+k*1.0, end=-79+k*1.0, fill=(120, 200, 255, a))
overlay(sweep.filter(ImageFilter.GaussianBlur(6)))

# Dashed flight path: quadratic curve from airport to the plane.
p0 = (ox, oy); p2 = (int(S*0.66), int(S*0.34)); p1 = (int(S*0.34), int(S*0.44))
def bez(t):
    return ((1-t)**2*p0[0] + 2*(1-t)*t*p1[0] + t**2*p2[0], (1-t)**2*p0[1] + 2*(1-t)*t*p1[1] + t**2*p2[1])
path = Image.new('RGBA', (S, S), (0,0,0,0))
pd = ImageDraw.Draw(path)
N = 400
pts = [bez(i/N) for i in range(N+1)]
# cumulative length for dashes
dash, gap = 70, 48
acc = 0; on = True; seg_start = 0
L = [0]
for i in range(1, len(pts)):
    L.append(L[-1] + math.dist(pts[i-1], pts[i]))
total = L[-1] - 150  # stop before the plane
pos = 0
while pos < total:
    a, b = pos, min(pos + dash, total)
    seg = [pts[i] for i in range(len(pts)) if a <= L[i] <= b]
    if len(seg) > 1:
        t = pos / total
        pd.line(seg, fill=(255, 255, 255, int(110 + 120*t)), width=26, joint='curve')
    pos += dash + gap
overlay(path)

# Airport dot with halo.
dot = Image.new('RGBA', (S, S), (0,0,0,0))
dd = ImageDraw.Draw(dot)
for r, a in [(120, 50), (84, 90)]:
    dd.ellipse([ox-r, oy-r, ox+r, oy+r], fill=(120, 200, 255, a))
dd.ellipse([ox-52, oy-52, ox+52, oy+52], fill=(255, 255, 255, 255))
dd.ellipse([ox-24, oy-24, ox+24, oy+24], fill=(40, 120, 230, 255))
overlay(dot)

# Airplane silhouette (top view, nose up), built at 1000x1000 then rotated.
P = 1000
plane = Image.new('RGBA', (P, P), (0,0,0,0))
ad = ImageDraw.Draw(plane)
c = P/2
body_w = 62
# fuselage
ad.rounded_rectangle([c-body_w, 90, c+body_w, 900], radius=body_w, fill='white')
# nose taper
ad.ellipse([c-body_w, 60, c+body_w, 260], fill='white')
# main wings (swept)
ad.polygon([(c-40, 430), (c-440, 640), (c-440, 700), (c-40, 590),
            (c+40, 590), (c+440, 700), (c+440, 640), (c+40, 430)], fill='white')
# tailplane
ad.polygon([(c-30, 780), (c-210, 880), (c-210, 920), (c-30, 875),
            (c+30, 875), (c+210, 920), (c+210, 880), (c+30, 780)], fill='white')
# engines
for sx in (-1, 1):
    ex = c + sx*230
    ad.rounded_rectangle([ex-34, 520, ex+34, 660], radius=30, fill='white')

# Heading: tangent of the path at the end, pointing up-right.
d = (p2[0]-p1[0], p2[1]-p1[1])
ang = math.degrees(math.atan2(d[0], -d[1]))  # 0 = up
plane = plane.rotate(-ang, resample=Image.BICUBIC, expand=True)
scale = 0.62
plane = plane.resize((int(plane.width*scale), int(plane.height*scale)), Image.LANCZOS)
pxy = (int(p2[0] - plane.width/2 + 40), int(p2[1] - plane.height/2 - 40))

# Plane glow
shadow = Image.new('RGBA', (S, S), (0,0,0,0))
alpha = plane.split()[3]
glowc = Image.new('RGBA', plane.size, (140, 205, 255, 0))
glowc.putalpha(alpha.point(lambda v: int(v*0.9)))
shadow.paste(glowc, pxy, glowc)
overlay(shadow.filter(ImageFilter.GaussianBlur(40)))

layer = Image.new('RGBA', (S, S), (0,0,0,0))
layer.paste(plane, pxy, plane)
overlay(layer)

out = img.convert('RGB').resize((1024, 1024), Image.LANCZOS)
out.save(sys.argv[1], optimize=True)
out.resize((256, 256), Image.LANCZOS).save('/tmp/icon_preview.png')
print('ok')
