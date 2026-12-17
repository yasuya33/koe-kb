# KoeStyle の App Store 用スクリーンショット（広告風）を作る。
# 1〜3 枚目は 1 枚の横長画像（パノラマ）を 3 つに切ったもの、4〜6 枚目は 1 枚ずつ。
# 使い方: python3 make_ad_shots.py [出力先]
#   出力先の既定は ../screenshots/ja。フォントは環境変数 KOE_FONT（Noto Sans JP の可変フォント）で指定する。
# 見出しの文言は、このファイルの中の各スライドの部分を直す。
import math, os, re, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "make_base_shots.py")
NOTO = os.environ.get("KOE_FONT", os.path.expanduser("~/fonts/NotoSansJP-VF.ttf"))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "screenshots", "ja")
os.makedirs(OUT, exist_ok=True)

src = open(SRC, encoding="utf-8").read().split('# --- 出力 ---')[0]
g = {}
exec(src, g)

def N(size, wght=500):
    f = ImageFont.truetype(NOTO, size); f.set_variation_by_axes([wght]); return f
g["F"] = lambda s: N(s, 450)

SW, SH = 980, 2130  # phone screen
def screen_frame(theme, head, sub):
    im = Image.new("RGB", (SW, SH), theme["bg"]); d = ImageDraw.Draw(im)
    d.text((90, 48), "9:41", font=N(40, 600), fill=theme["text"])
    return im, d, (0, 0, SW, SH)
g["frame"] = screen_frame

def phone(screen, scale=1.0):
    b = 26; w, h = SW + 2*b, SH + 2*b
    ph = Image.new("RGBA", (w, h), (0, 0, 0, 0)); d = ImageDraw.Draw(ph)
    d.rounded_rectangle((0, 0, w-1, h-1), radius=170, fill=(24, 24, 27, 255), outline=(120, 120, 128, 255), width=5)
    mask = Image.new("L", (SW, SH), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, SW-1, SH-1), radius=145, fill=255)
    ph.paste(screen, (b, b), mask)
    d.rounded_rectangle((w//2-120, b+30, w//2+120, b+100), radius=35, fill=(8, 8, 10, 255))
    if scale != 1.0:
        ph = ph.resize((int(w*scale), int(h*scale)), Image.LANCZOS)
    return ph

def place(canvas, ph, cx, cy, angle=0, shadow=True):
    if angle: ph = ph.rotate(angle, resample=Image.BICUBIC, expand=True)
    x, y = int(cx - ph.width/2), int(cy - ph.height/2)
    if shadow:
        a = ph.split()[3]
        sh = Image.new("RGBA", ph.size, (0, 0, 0, 0)); sh.putalpha(a.point(lambda v: int(v*0.55)))
        pad = 120
        big = Image.new("RGBA", (ph.width+2*pad, ph.height+2*pad), (0, 0, 0, 0)); big.paste(sh, (pad, pad))
        big = big.filter(ImageFilter.GaussianBlur(45))
        canvas.alpha_composite(big, (x-pad+30, y-pad+60))
    canvas.alpha_composite(ph, (max(x, -10**6), y)) if x >= 0 and y >= 0 else paste_clip(canvas, ph, x, y)

def paste_clip(canvas, im, x, y):
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0)); layer.paste(im, (x, y), im); canvas.alpha_composite(layer)

def glow(canvas, cx, cy, r, color, alpha=170):
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0)); d = ImageDraw.Draw(layer)
    d.ellipse((cx-r, cy-r, cx+r, cy+r), fill=color + (alpha,))
    canvas.alpha_composite(layer.filter(ImageFilter.GaussianBlur(r*0.55)))

def vgrad(size, top, bottom):
    w, h = size; im = Image.new("RGB", (1, h))
    for y in range(h):
        t = y/(h-1); im.putpixel((0, y), tuple(int(top[i]*(1-t)+bottom[i]*t) for i in range(3)))
    return im.resize((w, h)).convert("RGBA")

def lerp(a, b, t): return tuple(int(a[i]*(1-t)+b[i]*t) for i in range(3))

def pill(d, x, y, text, font, fg, bg, pad=(44, 22), anchor="l", outline=None):
    tw = d.textlength(text, font=font); asc, desc = font.getmetrics(); th = asc
    w, h = tw + 2*pad[0], th + 2*pad[1]
    if anchor == "c": x -= w/2
    d.rounded_rectangle((x, y, x+w, y+h), radius=h/2, fill=bg, outline=outline, width=3 if outline else 0)
    d.text((x+pad[0], y+pad[1]+asc*0.08), text, font=font, fill=fg)
    return w, h

def headline(d, cx, y, lines, size, color, wght=900, lh=1.18, maxw=1180):
    f = N(size, wght)
    while max(d.textlength(l, font=f) for l in lines) > maxw:
        size -= 4; f = N(size, wght)
    for ln in lines:
        d.text((cx, y), ln, font=f, fill=color, anchor="ma"); y += int(size*lh)
    return y

W, H = 1320, 2868
INK = (22, 23, 27); PAPER = (244, 241, 234); AQUA = (0, 128, 184); AQUA2 = (92, 200, 238); VERM = (200, 69, 45); VERM2 = (232, 102, 78); GOLD = (214, 170, 92)
W, H = 1320, 2868

# ---------------- panorama 1-3 ----------------
PW = W*3
pan = vgrad((PW, H), (18, 20, 30), (27, 31, 48))
glow(pan, 520, 2050, 700, AQUA, 150)
glow(pan, 2050, 1150, 620, VERM, 120)
glow(pan, 3500, 2200, 700, AQUA2, 110)
glow(pan, 3300, 300, 420, GOLD, 70)
d = ImageDraw.Draw(pan)

# washi-like speckle
import random
random.seed(7)
sp = Image.new("RGBA", pan.size, (0, 0, 0, 0)); sd = ImageDraw.Draw(sp)
for _ in range(2600):
    x, y = random.randrange(PW), random.randrange(H); r = random.choice([1, 1, 2, 3])
    sd.ellipse((x-r, y-r, x+r, y+r), fill=(255, 255, 255, random.randrange(10, 40)))
pan.alpha_composite(sp)

# voice ribbon: waveform bars (slice1) -> flowing lines (slice2) -> text lines (slice3)
rib = Image.new("RGBA", pan.size, (0, 0, 0, 0)); rd = ImageDraw.Draw(rib)
base = 1060
for i, x in enumerate(range(40, 1700, 34)):
    t = x/1700
    amp = (math.sin(x/53)*0.5 + math.sin(x/23+1)*0.3 + math.sin(x/11)*0.2)
    h = 60 + abs(amp)*330*(0.4+0.6*math.sin(math.pi*min(1, x/1500)))
    col = lerp(AQUA2, VERM2, t*0.8)
    rd.rounded_rectangle((x-9, base-h/2, x+9, base+h/2), radius=9, fill=col+(235,))
for k in range(5):
    pts = []
    for x in range(1500, 3000, 6):
        t = (x-1500)/1500
        amp = 220*(1-t)**1.4 + 14
        y = base + amp*math.sin(x/70 + k*0.9) * (1 - 0.12*k) + (k-2)*28*t
        pts.append((x, y))
    col = lerp(VERM2, PAPER, (k/4)*0.6)
    rd.line(pts, fill=col+(200-k*25,), width=8-k, joint="curve")
# text lines in slice3 behind phone
for j in range(5):
    y = base - 140 + j*70
    x0 = 2*W+760 + (j%2)*40; x1 = x0 + 260 + (j % 3)*90
    rd.rounded_rectangle((x0, y, x1, y+22), radius=11, fill=PAPER+(200,))
rib = Image.alpha_composite(rib.filter(ImageFilter.GaussianBlur(14)).point(lambda v: v), rib)
pan.alpha_composite(rib)

d = ImageDraw.Draw(pan)
heads = [("話す。", "「えーと」も「あの」も気にせず音声入力"), ("整う。", "句読点を入れて、言いよどみは消す"), ("入力する。", "いつものアプリに、キーボードから")]
for i, (hd, sb) in enumerate(heads):
    cx = W*i + W//2
    d.text((cx, 190), "KoeStyle", font=N(46, 700), fill=PAPER+(190,) if False else (200, 196, 186), anchor="ma")
    headline(d, cx, 300, [hd], 230, PAPER)
    fs = 60
    while d.textlength(sb, font=N(fs, 600)) > 1200: fs -= 2
    d.text((cx, 600), sb, font=N(fs, 600), fill=(222, 216, 204), anchor="ma")

# phones
ph1 = phone(g["shot5"]().resize((SW, SH)) if False else g["shot5"](), 0.86)
place(pan, ph1, 680, 2230, angle=-7)
ph2 = phone(g["shot1"](), 0.86)
place(pan, ph2, W+680, 2270, angle=5)
ph3 = phone(g["shot2"](), 0.86)
place(pan, ph3, 2*W+640, 2230, angle=-4)

# floating chips (kept inside each slice)
d = ImageDraw.Draw(pan)
f = N(52, 700)
w, h = pill(d, 110, 1230, "えーと", f, (255, 255, 255), (255, 255, 255, 40) if False else (60, 62, 78))
d.line((110+30, 1230+h/2, 110+w-30, 1230+h/2), fill=VERM2, width=8)
w, h = pill(d, 900, 1300, "あの", f, (255, 255, 255), (60, 62, 78))
d.line((900+30, 1300+h/2, 900+w-30, 1300+h/2), fill=VERM2, width=8)
pill(d, W+90, 1250, "、 句読点", f, INK, PAPER)
pill(d, W+880, 1300, "。 自動", f, INK, PAPER)
pill(d, 2*W+90, 1250, "メモ", f, PAPER, AQUA)
pill(d, 2*W+420, 1110, "メール", f, PAPER, AQUA)
pill(d, 2*W+850, 1290, "メッセージ", f, PAPER, AQUA)

pan_rgb = pan.convert("RGB")
pan_rgb.save(f"{OUT}/panorama_1-3.png")
for i in range(3):
    pan_rgb.crop((W*i, 0, W*(i+1), H)).save(f"{OUT}/0{i+1}_iphone69.png")

# ---------------- singles 4-6 ----------------
def single(bg_top, bg_bot, glows, head, sub, shot, angle, cards, fg=PAPER, subfg=(240, 232, 220)):
    c = vgrad((W, H), bg_top, bg_bot)
    for gx, gy, gr, gc, ga in glows: glow(c, gx, gy, gr, gc, ga)
    d = ImageDraw.Draw(c)
    d.text((W//2, 190), "KoeStyle", font=N(46, 700), fill=subfg, anchor="ma")
    y = headline(d, W//2, 290, head, 150, fg)
    d.text((W//2, y+30), sub, font=N(58, 600), fill=subfg, anchor="ma")
    place(c, phone(shot, 0.84), W//2+30, 2150, angle=angle)
    d = ImageDraw.Draw(c)
    for (x, y0, txt, fgc, bgc) in cards:
        pill(d, x, y0, txt, N(54, 800), fgc, bgc)
    return c.convert("RGB")

s4 = single((150, 48, 30), (204, 82, 52), [(1100, 1300, 500, GOLD, 90), (200, 2500, 600, (120, 20, 10), 120)],
            ["長い会議も、", "議事録に。"], "要点・決まったこと・やることに整理", g["shot3"](), 4,
            [(60, 1060, "要点", VERM, PAPER), (800, 1130, "決まったこと", VERM, PAPER), (60, 2500, "やること", VERM, PAPER)])
s5 = single((0, 92, 140), (0, 140, 196), [(250, 1200, 520, AQUA2, 120), (1150, 2600, 600, (0, 50, 90), 140)],
            ["あとから、", "メールの文にも。"], "履歴から、箇条書きや要約に作り直せる", g["shot4"](), -4,
            [(860, 1080, "箇条書き", AQUA, PAPER), (60, 1150, "要約", AQUA, PAPER), (950, 2480, "メール", AQUA, PAPER)])
s6 = single((14, 14, 17), (30, 30, 36), [(660, 1700, 620, VERM, 90), (1200, 600, 400, AQUA, 70)],
            ["声も文章も、", "iPhoneの中で。"], "標準の設定なら、外に送りません", g["shot5"](), 0,
            [(60, 1030, "端末の中で文字起こし", INK, PAPER), (440, 1160, "クラウドのAIは同意してから", PAPER, VERM)], fg=PAPER, subfg=(200, 196, 186))
for i, im in enumerate([s4, s5, s6], 4): im.save(f"{OUT}/0{i}_iphone69.png")

# contact sheet (panorama joined, gaps between singles)
tw = 440; th = int(H*tw/W); gap = 40
ims = [Image.open(f"{OUT}/0{i}_iphone69.png") for i in range(1, 7)]
sheet = Image.new("RGB", (gap + 6*tw + 5*12 + 3*gap, th + 2*gap + 70), (255, 255, 255)); sd = ImageDraw.Draw(sheet)
x = gap
for i, im in enumerate(ims):
    sheet.paste(im.resize((tw, th), Image.LANCZOS), (x, gap))
    sd.text((x+tw//2, gap+th+15), str(i+1), font=N(40, 600), fill=(60, 60, 60), anchor="ma")
    x += tw + (12 if i != 2 else 3*gap + 12)
sheet.save(f"{OUT}/overview.png")
print("ok")
