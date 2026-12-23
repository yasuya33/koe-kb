# App Store の製品ページ上部のヘッダー画像（3840x1646、透過なし）を作る。
# 未登録だと iOS 27 の App Store はスクリーンショットを切り抜いて上部に出すとみられるので、専用の 1 枚を置く。
# 使い方: python make_header.py [出力先の png]（フォントは make_ad_shots.py と同じ KOE_FONT）
import math, os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
NOTO = os.environ.get("KOE_FONT", os.path.expanduser("~/fonts/NotoSansJP-VF.ttf"))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "header", "ja", "header_3840x1646.png")
W, H = 3840, 1646
SAFE = (1097, 493, 1097 + 1646, 493 + 661)  # Apple の指定。見せたいものはこの中に置く
PAPER = (244, 241, 234); AQUA = (0, 128, 184); AQUA2 = (92, 200, 238); VERM = (200, 69, 45); VERM2 = (232, 102, 78)

def font(size, wght):
    f = ImageFont.truetype(NOTO, size); f.set_variation_by_axes([wght]); return f

def lerp(a, b, t): return tuple(int(a[i]*(1-t)+b[i]*t) for i in range(3))

def glow(im, cx, cy, r, color, alpha):
    layer = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).ellipse((cx-r, cy-r, cx+r, cy+r), fill=color + (alpha,))
    im.alpha_composite(layer.filter(ImageFilter.GaussianBlur(r*0.55)))

im = Image.new("RGBA", (W, H), (20, 23, 34, 255))
glow(im, 700, 1100, 700, AQUA, 150)
glow(im, 1920, 900, 620, VERM, 100)
glow(im, 3150, 1000, 700, AQUA2, 100)

# 声の帯: 波形（左）→ 流れる線（中）→ 文字の行（右）。端は切れてよい飾り
rib = Image.new("RGBA", im.size, (0, 0, 0, 0)); d = ImageDraw.Draw(rib)
base = 1010
for x in range(40, 1600, 34):
    amp = math.sin(x/53)*0.5 + math.sin(x/23+1)*0.3 + math.sin(x/11)*0.2
    h = 30 + abs(amp)*240
    d.rounded_rectangle((x-9, base-h/2, x+9, base+h/2), radius=9, fill=lerp(AQUA2, VERM2, x/1600*0.8) + (235,))
for k in range(5):
    pts = []
    for x in range(1600, 2700, 6):
        t = (x-1600)/1100
        pts.append((x, base + (110*(1-t)**1.4 + 8)*math.sin(x/70 + k*0.9)*(1-0.12*k) + (k-2)*14*t))
    d.line(pts, fill=lerp(VERM2, PAPER, k*0.15) + (200-k*25,), width=8-k, joint="curve")
for row, y in enumerate((base-70, base, base+70)):
    x = 2760 + row % 2 * 50
    for n, w in enumerate((420, 300, 260)):
        d.rounded_rectangle((x, y-11, x+w, y+11), radius=11, fill=PAPER + (200-n*50,))
        x += w + 40
im.alpha_composite(rib.filter(ImageFilter.GaussianBlur(14)))
im.alpha_composite(rib)

d = ImageDraw.Draw(im)
def center(y, text, size, wght, color):
    f = font(size, wght)
    box = d.textbbox((W//2, y), text, font=f, anchor="ma")
    assert SAFE[0] <= box[0] and box[2] <= SAFE[2] and SAFE[1] <= box[1] and box[3] <= SAFE[3], (text, box)
    d.text((W//2, y), text, font=f, fill=color, anchor="ma")

center(520, "話す。整う。入力する。", 144, 900, PAPER)
center(750, "声で書く、日本語キーボード", 72, 600, (222, 216, 204))

os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
im.convert("RGB").save(OUT)
print("ok", OUT)
