# KoeStyle の画面を、アプリの SwiftUI のコード（store/1.1.2 = 1.1.2 ビルド 35）に合わせて描く。
# 実機で撮った画面ではなく、色・文字の大きさ・並び・文言をコードから写した再現図。
# make_ad_shots.py が読み込んで、広告風のスクリーンショットの電話の中に入れる。
#
# 写したところ（store/1.1.2 のファイル）:
# - 色: KoeShared/KoeTheme.swift（紙 #F4F1EA・墨 #17171A・水色・朱・藍・緑）
# - ホーム: MainApp/Features/Koe/KoeHomeView.swift（見出し・状態の札・形の一覧・墨の丸・最新の結果のカード）
# - 録音ボタン: KoeOrb.swift（196pt の丸、声の線、録音中は朱の丸と四角）
# - 履歴の全文と「形を変える」: KoeHistorySheet.swift
# - 議事録の形: KoeMinutes.swift / KoeNotesFormat.swift（■ 概要・話した内容・決まったこと・やること・未決・確認すること）
# - キーボードの上の段: AzooKeyCore/.../KeyboardBar/KoeBar.swift（形の札・履歴・ペースト・KoeStyle の録音ボタン）
# - 外部の AI への送信の同意: KoeCloudConsent.swift
# SF Symbols は使えないので、アイコンは形の近い図で描いている。
import math, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
FONT = os.environ.get("KOE_FONT", os.path.expanduser("~/fonts/NotoSansJP-VF.ttf"))
MARK = os.path.join(HERE, "assets", "KoeStyleMark.png")

SW, SH = 980, 2130            # 電話の画面（6.9 インチ 440×956pt を 980px に）
S = SW / 440                  # 1pt あたりの px
TOP = 59                      # 状態バーの高さ（pt）


def P(v):
    return int(round(v * S))


_fonts = {}


def font(pt, wght=400):
    key = (pt, wght)
    if key not in _fonts:
        f = ImageFont.truetype(FONT, max(8, int(round(pt * S))))
        try:
            f.set_variation_by_axes([wght])
        except Exception:
            pass
        _fonts[key] = f
    return _fonts[key]


def hexc(v, a=255):
    return ((v >> 16) & 255, (v >> 8) & 255, v & 255, a)


# KoeTheme.swift のライト / ダーク
LIGHT = dict(bg=hexc(0xF4F1EA), surface=hexc(0xFBFAF6), stroke=hexc(0x16171B, 26), text=hexc(0x16171B),
             sub=hexc(0x5E5A52), ter=hexc(0x6E695F), idle=hexc(0x0080B8), rec=hexc(0xC8452D),
             proc=hexc(0x3D4F9F), ok=hexc(0x2E7D5B), ink=hexc(0x16171B), inkline=hexc(0x0080B8),
             onink=hexc(0xFBFAF6), onaccent=(255, 255, 255, 255), dark=False)
DARK = dict(bg=hexc(0x17171A), surface=hexc(0x222226), stroke=(255, 255, 255, 26), text=hexc(0xEDEAE3),
            sub=hexc(0xA8A398), ter=hexc(0x8F8A80), idle=hexc(0x5CC8EE), rec=hexc(0xE8664E),
            proc=hexc(0x8E9CE0), ok=hexc(0x5CC79A), ink=hexc(0xEDEAE3), inkline=hexc(0x17171A),
            onink=hexc(0x17171A), onaccent=hexc(0x17171A), dark=True)


def alpha(c, a):
    return (c[0], c[1], c[2], int(a))


# ---------------- 土台 ----------------

def comp(im, layer):
    """重ねる（RGB の画面に、透けた層を載せる）"""
    im.paste(layer, (0, 0), layer)


def canvas(t):
    im = Image.new("RGB", (SW, SH), t["bg"][:3])
    return im, ImageDraw.Draw(im, "RGBA")


def status_bar(d, t):
    d.text((P(48), P(22)), "9:41", font=font(17, 600), fill=t["text"], anchor="mm")
    # 電波・Wi-Fi・電池（右上）
    x = SW - P(28)
    d.rounded_rectangle((x - P(27), P(16), x, P(28)), radius=P(4), outline=t["text"], width=max(2, P(1)))
    d.rounded_rectangle((x - P(25), P(18), x - P(5), P(26)), radius=P(2), fill=t["text"])
    for i in range(4):
        bx = x - P(60) + i * P(5)
        d.rounded_rectangle((bx, P(27) - P(3 + i * 2.5), bx + P(3), P(27)), radius=P(1), fill=t["text"])


def backdrop(im, t, accent):
    """KoeBackdrop: 紙の色、状態の色の弱い光、22pt おきの点、下へ紙の色に溶かす"""
    w, h = im.size
    glow = Image.new("RGBA", im.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    cx, cy, r = w * 0.5, h * 0.45, P(300)
    gd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=alpha(accent, 30))
    comp(im, glow.filter(ImageFilter.GaussianBlur(P(90))))
    dots = Image.new("RGBA", im.size, (0, 0, 0, 0))
    dd = ImageDraw.Draw(dots)
    step = 22 * S
    y = step / 2
    while y < h:
        x = step / 2
        while x < w:
            rr = 0.7 * S
            dd.ellipse((x - rr, y - rr, x + rr, y + rr), fill=alpha(t["text"], 13))
            x += step
        y += step
    comp(im, dots)
    fade = Image.new("RGBA", im.size, (0, 0, 0, 0))
    fd = ImageDraw.Draw(fade)
    for yy in range(h // 2, h):
        a = int(230 * (yy - h / 2) / (h / 2))
        fd.line((0, yy, w, yy), fill=alpha(t["bg"], a))
    comp(im, fade)


def glass(d, box, t, r=22):
    d.rounded_rectangle(box, radius=P(r), fill=t["surface"], outline=t["stroke"], width=max(1, P(0.5)))


def capsule(d, box, fill, outline=None, width=1):
    h = box[3] - box[1]
    d.rounded_rectangle(box, radius=h / 2, fill=fill, outline=outline, width=width)


def tw(d, s, f):
    return d.textlength(s, font=f)


def wrap(d, text, f, maxw):
    out = []
    for para in text.split("\n"):
        cur = ""
        for ch in para:
            if tw(d, cur + ch, f) > maxw and cur:
                # 句読点を行頭に置かない
                if ch in "、。，．）」』！？":
                    cur += ch
                    continue
                out.append(cur)
                cur = ch
            else:
                cur += ch
        out.append(cur)
    return out


def text_lines(d, x, y, text, f, fill, maxw, lh, limit=None):
    lines = wrap(d, text, f, maxw)
    if limit and len(lines) > limit:
        lines = lines[:limit]
        last = lines[-1]
        while tw(d, last + "…", f) > maxw:
            last = last[:-1]
        lines[-1] = last + "…"
    for ln in lines:
        d.text((x, y), ln, font=f, fill=fill)
        y += lh
    return y


# ---------------- アイコン（SF Symbols の代わり） ----------------

def ic_slider(d, cx, cy, c, s=15):
    w = P(s) * 0.62
    for i, k in enumerate([-0.35, 0, 0.35]):
        y = cy + (i - 1) * P(s) * 0.36
        d.line((cx - w, y, cx + w, y), fill=c, width=max(2, P(1.8)))
        kx = cx + w * k * 1.6
        r = P(2.6)
        d.ellipse((kx - r, y - r, kx + r, y + r), fill=c)


def ic_share(d, cx, cy, c, s=12):
    u = P(s) / 2
    wdt = max(2, P(1.6))
    d.line((cx, cy - u * 1.1, cx, cy + u * 0.35), fill=c, width=wdt)
    d.line((cx - u * 0.45, cy - u * 0.65, cx, cy - u * 1.1, cx + u * 0.45, cy - u * 0.65), fill=c, width=wdt)
    d.line((cx - u * 0.45, cy - u * 0.2, cx - u * 0.8, cy - u * 0.2, cx - u * 0.8, cy + u * 1.0,
            cx + u * 0.8, cy + u * 1.0, cx + u * 0.8, cy - u * 0.2, cx + u * 0.45, cy - u * 0.2), fill=c, width=wdt)


def ic_copy(d, cx, cy, c, s=12):
    u = P(s) / 2
    wdt = max(2, P(1.5))
    d.rounded_rectangle((cx - u * 0.75, cy - u * 0.95, cx + u * 0.45, cy + u * 0.55), radius=P(2), outline=c, width=wdt)
    d.rounded_rectangle((cx - u * 0.45, cy - u * 0.6, cx + u * 0.8, cy + u * 0.95), radius=P(2), outline=c, width=wdt)


def ic_check(d, cx, cy, c, s=12):
    u = P(s) / 2
    d.line((cx - u * 0.8, cy, cx - u * 0.2, cy + u * 0.6, cx + u * 0.85, cy - u * 0.6), fill=c, width=max(2, P(2)), joint="curve")


def ic_clock(d, cx, cy, c, s=15):
    u = P(s) / 2
    wdt = max(2, P(1.6))
    d.arc((cx - u, cy - u, cx + u, cy + u), 200, 520, fill=c, width=wdt)
    d.line((cx, cy - u * 0.5, cx, cy, cx + u * 0.4, cy + u * 0.3), fill=c, width=wdt)
    d.polygon([(cx - u * 1.15, cy - u * 0.15), (cx - u * 0.6, cy - u * 0.15), (cx - u * 0.88, cy + u * 0.35)], fill=c)


def ic_chev(d, cx, cy, c, s=12, left=False):
    u = P(s) / 2
    k = -1 if left else 1
    d.line((cx - k * u * 0.3, cy - u * 0.6, cx + k * u * 0.3, cy, cx - k * u * 0.3, cy + u * 0.6), fill=c, width=max(2, P(2)), joint="curve")


def ic_chev_down(d, cx, cy, c, s=10):
    u = P(s) / 2
    d.line((cx - u * 0.6, cy - u * 0.3, cx, cy + u * 0.3, cx + u * 0.6, cy - u * 0.3), fill=c, width=max(2, P(1.8)), joint="curve")


def star4(d, cx, cy, r, c):
    pts = []
    for i in range(8):
        a = math.pi / 4 * i - math.pi / 2
        rr = r if i % 2 == 0 else r * 0.32
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(pts, fill=c)


def ic_sparkles(d, cx, cy, c, s=12):
    u = P(s) / 2
    star4(d, cx - u * 0.15, cy + u * 0.1, u * 0.85, c)
    star4(d, cx + u * 0.7, cy - u * 0.65, u * 0.38, c)


def ic_wand(d, cx, cy, c, s=12):
    u = P(s) / 2
    d.line((cx - u * 0.8, cy + u * 0.8, cx + u * 0.2, cy - u * 0.2), fill=c, width=max(2, P(1.8)))
    star4(d, cx + u * 0.5, cy - u * 0.5, u * 0.55, c)
    star4(d, cx - u * 0.5, cy - u * 0.75, u * 0.3, c)


def ic_star(d, cx, cy, c, s=14):
    u = P(s) / 2
    pts = []
    for i in range(10):
        a = math.pi / 5 * i - math.pi / 2
        rr = u if i % 2 == 0 else u * 0.45
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(pts, outline=c, width=max(2, P(1.5)))


def ic_clipboard(d, cx, cy, c, s=16):
    u = P(s) / 2
    wdt = max(2, P(1.5))
    d.rounded_rectangle((cx - u * 0.7, cy - u * 0.8, cx + u * 0.7, cy + u * 0.95), radius=P(2.5), outline=c, width=wdt)
    d.rounded_rectangle((cx - u * 0.35, cy - u * 1.0, cx + u * 0.35, cy - u * 0.65), radius=P(1.5), fill=c)


def ic_doc_up(d, cx, cy, c, s=17):
    u = P(s) / 2
    wdt = max(2, P(1.6))
    d.rounded_rectangle((cx - u * 0.7, cy - u * 0.9, cx + u * 0.7, cy + u * 0.9), radius=P(2), outline=c, width=wdt)
    d.line((cx, cy + u * 0.45, cx, cy - u * 0.4), fill=c, width=wdt)
    d.line((cx - u * 0.35, cy - u * 0.05, cx, cy - u * 0.4, cx + u * 0.35, cy - u * 0.05), fill=c, width=wdt)


def ic_building(d, cx, cy, c, s=17):
    u = P(s) / 2
    wdt = max(2, P(1.6))
    d.rectangle((cx - u * 0.8, cy - u * 0.4, cx - u * 0.05, cy + u * 0.9), outline=c, width=wdt)
    d.rectangle((cx + u * 0.05, cy - u * 0.9, cx + u * 0.8, cy + u * 0.9), outline=c, width=wdt)


def ic_shield(d, cx, cy, c, s=17):
    u = P(s) / 2
    wdt = max(2, P(1.6))
    d.line((cx, cy - u, cx + u * 0.8, cy - u * 0.6, cx + u * 0.7, cy + u * 0.3, cx, cy + u, cx - u * 0.7, cy + u * 0.3,
            cx - u * 0.8, cy - u * 0.6, cx, cy - u), fill=c, width=wdt, joint="curve")
    d.rounded_rectangle((cx - u * 0.3, cy - u * 0.05, cx + u * 0.3, cy + u * 0.45), radius=P(1), fill=c)


def ic_iphone(d, cx, cy, c, s=17):
    u = P(s) / 2
    d.rounded_rectangle((cx - u * 0.55, cy - u, cx + u * 0.55, cy + u), radius=P(3), outline=c, width=max(2, P(1.6)))


def ic_undo(d, cx, cy, c, s=16):
    u = P(s) / 2
    wdt = max(2, P(1.7))
    d.arc((cx - u * 0.8, cy - u * 0.5, cx + u * 0.9, cy + u * 0.9), 180, 400, fill=c, width=wdt)
    d.polygon([(cx - u * 1.05, cy + u * 0.05), (cx - u * 0.55, cy + u * 0.05), (cx - u * 0.8, cy - u * 0.45)], fill=c)


def ic_delete(d, cx, cy, c, s=20):
    u = P(s) / 2
    wdt = max(2, P(1.6))
    d.line((cx - u * 0.4, cy - u * 0.55, cx + u * 0.9, cy - u * 0.55, cx + u * 0.9, cy + u * 0.55, cx - u * 0.4, cy + u * 0.55,
            cx - u * 0.95, cy, cx - u * 0.4, cy - u * 0.55), fill=c, width=wdt, joint="curve")
    d.line((cx - u * 0.05, cy - u * 0.25, cx + u * 0.5, cy + u * 0.25), fill=c, width=wdt)
    d.line((cx + u * 0.5, cy - u * 0.25, cx - u * 0.05, cy + u * 0.25), fill=c, width=wdt)


def ic_globe(d, cx, cy, c, s=20):
    u = P(s) / 2
    wdt = max(2, P(1.4))
    d.ellipse((cx - u, cy - u, cx + u, cy + u), outline=c, width=wdt)
    d.ellipse((cx - u * 0.45, cy - u, cx + u * 0.45, cy + u), outline=c, width=wdt)
    d.line((cx - u, cy, cx + u, cy), fill=c, width=wdt)


# ---------------- 部品 ----------------

def bezier(p0, p1, p2, p3, n=24):
    out = []
    for i in range(n + 1):
        s = i / n
        a = (1 - s) ** 3
        b = 3 * (1 - s) ** 2 * s
        c = 3 * (1 - s) * s * s
        e = s ** 3
        out.append((a * p0[0] + b * p1[0] + c * p2[0] + e * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + e * p3[1]))
    return out


def voice_line(cx, cy, size):
    """KoeVoiceLine（106×108 の下絵の座標を size の正方形に）"""
    def q(x, y):
        return (cx - size / 2 + (x - 8.5) * size / 106, cy - size / 2 + (y - 6) * size / 108)
    pts = []
    pts += bezier(q(33, 62), q(40, 42), q(47, 82), q(55, 60))
    pts += bezier(q(55, 60), q(63, 38), q(70, 83), q(78, 59))[1:]
    pts += bezier(q(78, 59), q(83, 47), q(87, 58), q(90, 57))[1:]
    return pts


def orb(im, cx, cy, t, phase="idle"):
    d = ImageDraw.Draw(im, "RGBA")
    # 影
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    r = P(98)
    sd.ellipse((cx - r, cy - r + P(6), cx + r, cy + r + P(6)), fill=alpha(t["text"], 36))
    comp(im, sh.filter(ImageFilter.GaussianBlur(P(14))))
    d = ImageDraw.Draw(im, "RGBA")
    if phase == "recording":
        rr = P(107) + P(5)
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), outline=alpha(t["rec"], 150), width=max(3, P(3)))
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=t["rec"])
        q = P(22)
        d.rounded_rectangle((cx - q, cy - q, cx + q, cy + q), radius=P(10), fill=t["onink"])
    else:
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=t["ink"])
        d.line(voice_line(cx, cy, P(196)), fill=t["inkline"], width=P(10), joint="curve")
        for (x, y) in (voice_line(cx, cy, P(196))[0], voice_line(cx, cy, P(196))[-1]):
            e = P(5)
            d.ellipse((x - e, y - e, x + e, y + e), fill=t["inkline"])


def mark_tile(im, x, y, pt=40):
    m = Image.open(MARK).convert("RGBA").resize((P(pt), P(pt)), Image.LANCZOS)
    mask = Image.new("L", m.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, m.width - 1, m.height - 1), radius=P(pt / 4), fill=255)
    im.paste(m, (x, y), mask)


def home_header(im, d, t, pill_text, pill_color):
    x0 = P(20)
    y = P(TOP + 8)
    # 見出しの高さ: largeTitle(34) + caption(12)
    hh = P(57)
    mark_tile(im, x0, y + (hh - P(40)) // 2)
    d.text((x0 + P(50), y - P(4)), "KoeStyle", font=font(32, 600), fill=t["text"])
    d.text((x0 + P(51), y + P(40)), "話して、整えて、入力する", font=font(12), fill=t["ter"])
    # 設定（ガラスの丸）
    gx = SW - P(20) - P(40)
    gy = y + (hh - P(40)) // 2
    d.ellipse((gx, gy, gx + P(40), gy + P(40)), fill=t["surface"], outline=t["stroke"], width=max(1, P(0.5)))
    ic_slider(d, gx + P(20), gy + P(20), t["text"])
    # 状態の札
    f = font(12, 600)
    w = P(12) * 2 + P(7) + P(6) + tw(d, pill_text, f)
    px = gx - P(10) - w
    py = y + (hh - P(30)) // 2
    d.rounded_rectangle((px, py, px + w, py + P(30)), radius=P(15), fill=t["surface"], outline=t["stroke"], width=max(1, P(0.5)))
    cr = P(3.5)
    cxp = px + P(12) + cr
    glow = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((cxp - P(7), py + P(15) - P(7), cxp + P(7), py + P(15) + P(7)), fill=alpha(pill_color, 140))
    comp(im, glow.filter(ImageFilter.GaussianBlur(P(3))))
    d = ImageDraw.Draw(im, "RGBA")
    d.ellipse((cxp - cr, py + P(15) - cr, cxp + cr, py + P(15) + cr), fill=pill_color)
    d.text((px + P(12) + P(7) + P(6), py + P(15)), pill_text, font=f, fill=t["text"], anchor="lm")
    return d, y + hh


def mode_chips(d, t, y, selected="おまかせ"):
    x = P(20)
    f_sel, f = font(15, 600), font(15)
    for name in ["おまかせ", "原文", "箇条書き", "要約", "議事録", "メール"]:
        sel = name == selected
        ff = f_sel if sel else f
        w = tw(d, name, ff) + P(28)
        h = P(36)
        if sel:
            capsule(d, (x, y, x + w, y + h), alpha(t["idle"], 41), alpha(t["idle"], 140), max(2, P(0.8)))
        else:
            capsule(d, (x, y, x + w, y + h), t["surface"], t["stroke"], max(1, P(0.8)))
        d.text((x + P(14), y + h / 2), name, font=ff, fill=t["text"] if sel else t["sub"], anchor="lm")
        x += w + P(8)
    return y + P(36)


def latest_card(d, t, y, meta, text, copied=False, count=23):
    x0, x1 = P(20), SW - P(20)
    f = font(17)
    lines = wrap(d, text, f, x1 - x0 - P(32))[:4]
    h = P(16) + P(28) + P(10) + len(lines) * P(23) + P(10) + P(1) + P(10) + P(22) + P(16)
    glass(d, (x0, y, x1, y + h), t)
    cy = y + P(16) + P(14)
    d.text((x0 + P(16), cy), meta, font=font(12, 600), fill=t["ter"], anchor="lm")
    # コピーと共有
    fc = font(12, 600)
    label = "コピー済み" if copied else "コピー"
    col = t["ok"] if copied else t["idle"]
    w = P(10) * 2 + P(14) + P(5) + tw(d, label, fc)
    bx = x1 - P(16) - w
    capsule(d, (bx, cy - P(13), bx + w, cy + P(13)), alpha(col, 31))
    (ic_check if copied else ic_copy)(d, bx + P(10) + P(7), cy, col, 11)
    d.text((bx + P(10) + P(14) + P(5), cy), label, font=fc, fill=col, anchor="lm")
    sx = bx - P(8) - P(30)
    capsule(d, (sx, cy - P(14), sx + P(30), cy + P(14)), alpha(t["idle"], 31))
    ic_share(d, sx + P(15), cy, t["idle"], 11)
    ty = y + P(16) + P(28) + P(10)
    for ln in lines:
        d.text((x0 + P(16), ty), ln, font=f, fill=t["text"])
        ty += P(23)
    ty += P(10)
    d.line((x0 + P(16), ty, x1 - P(16), ty), fill=t["stroke"], width=max(1, P(0.6)))
    ty += P(10) + P(11)
    ic_clock(d, x0 + P(16) + P(8), ty, t["text"], 14)
    fm = font(15, 500)
    d.text((x0 + P(16) + P(24), ty), "履歴", font=fm, fill=t["text"], anchor="lm")
    d.text((x0 + P(16) + P(24) + tw(d, "履歴", fm) + P(8), ty), f"{count} 件", font=fm, fill=t["ter"], anchor="lm")
    ic_chev(d, x1 - P(16) - P(5), ty, t["ter"], 11)
    d.text((x1 - P(16) - P(16), ty), "左へめくっても開けます", font=font(12), fill=t["ter"], anchor="rm")
    return y + h


def home_screen(t, phase, latest_meta, latest_text, copied=False, timer="0:12"):
    im, d = canvas(t)
    backdrop(im, t, t["rec"] if phase == "recording" else t["idle"])
    d = ImageDraw.Draw(im, "RGBA")
    status_bar(d, t)
    pill = {"recording": ("録音中", t["rec"]), "idle": ("準備OK", t["idle"])}[phase]
    d, y = home_header(im, d, t, *pill)
    y = mode_chips(d, t, y + P(18))
    y += P(52)
    cx, cy = SW // 2, y + P(124)
    orb(im, cx, cy, t, phase)
    d = ImageDraw.Draw(im, "RGBA")
    y = cy + P(124) + P(14)
    if phase == "recording":
        d.text((cx, y), timer, font=font(34, 300), fill=t["text"], anchor="ma")
        d.text((cx, y + P(48)), "止めると文字になります", font=font(13), fill=t["sub"], anchor="ma")
    else:
        d.text((cx, y), "タップして話す", font=font(22, 500), fill=t["text"], anchor="ma")
    card_h_guess = P(220)
    latest_card(d, t, SH - P(34) - P(16) - card_h_guess, latest_meta, latest_text, copied)
    return im


# ---------------- 画面 ----------------

def screen_home_recording():
    """1 枚目: 録音中のホーム（ダーク）"""
    return home_screen(DARK, "recording", "18:40・おまかせ・32秒",
                       "来週の出張の持ち物。ノートパソコンと充電器、名刺を多めに持っていきます。")


def screen_home_result():
    """2 枚目: 話し終えて、整った文がコピーされたところ（ライト）"""
    return home_screen(LIGHT, "idle", "9:41・おまかせ・14秒",
                       "明日の会議の資料は、午前中にお送りします。内容をご確認のうえ、気になる点があれば教えてください。",
                       copied=True)


def nav_bar(d, t, title, back="履歴"):
    y = P(TOP) + P(22)
    ic_chev(d, P(22), y, t["idle"], 18, left=True)
    d.text((P(34), y), back, font=font(17), fill=t["idle"], anchor="lm")
    d.text((SW // 2, y), title, font=font(17, 600), fill=t["text"], anchor="mm")
    return P(TOP) + P(44)


def mode_chip(d, t, x, y, name):
    f = font(12, 600)
    w = P(10) * 2 + P(14) + P(4) + tw(d, name, f)
    capsule(d, (x, y, x + w, y + P(26)), alpha(t["idle"], 31))
    ic_sparkles(d, x + P(10) + P(6), y + P(13), t["idle"], 11)
    d.text((x + P(10) + P(14) + P(4), y + P(13)), name, font=f, fill=t["idle"], anchor="lm")
    return x + w


def action_bar(im, t, show_restyle=True):
    d = ImageDraw.Draw(im, "RGBA")
    y0 = SH - P(34) - P(70)
    bar = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(bar).rectangle((0, y0, SW, SH), fill=alpha(t["surface"], 235))
    comp(im, bar)
    d = ImageDraw.Draw(im, "RGBA")
    d.line((0, y0, SW, y0), fill=t["stroke"], width=1)
    n = 3 if show_restyle else 2
    gap = P(10)
    w = (SW - P(32) - gap * (n - 1)) / n
    y = y0 + P(10)
    h = P(50)
    f = font(15, 600)
    specs = [("コピー", ic_copy, t["idle"], True), ("共有", ic_share, t["text"], False)]
    if show_restyle:
        specs.append(("形を変える", ic_wand, t["proc"], False))
    boxes = []
    for i, (label, icon, col, prominent) in enumerate(specs):
        x = P(16) + i * (w + gap)
        if prominent:
            capsule(d, (x, y, x + w, y + h), col)
            fg = t["onaccent"]
        else:
            capsule(d, (x, y, x + w, y + h), alpha(col, 30))
            fg = col
        cw = P(16) + P(6) + tw(d, label, f)
        sx = x + (w - cw) / 2
        icon(d, sx + P(8), y + h / 2, fg, 13)
        d.text((sx + P(22), y + h / 2), label, font=f, fill=fg, anchor="lm")
        boxes.append((x, y, x + w, y + h))
    # ホームインジケーター
    d.rounded_rectangle((SW // 2 - P(70), SH - P(13), SW // 2 + P(70), SH - P(8)), radius=P(3), fill=t["text"])
    return boxes


MINUTES = """■ 概要
週次の定例。新機能の公開時期と、テスト版の配り方を話した。

■ 話した内容
・問い合わせは先月より2割減った
・新機能は1月中旬の公開を目標にする

■ 決まったこと
・テスト版は来週から社内で配る
・説明資料は山田さんが作る

■ やること
・田中：テスト版の配布手順をまとめる（金曜まで）
・佐藤：アンケートの項目を見直す

■ 未決・確認すること
・社外向けの説明会の日程"""


def detail_body(d, t, y, mode, meta, text):
    x = P(20)
    e = mode_chip(d, t, x, y, mode)
    d.text((e + P(8), y + P(13)), meta, font=font(12), fill=t["ter"], anchor="lm")
    y += P(26) + P(14)
    f = font(17)
    fb = font(17, 600)
    for ln in wrap(d, text, f, SW - P(40)):
        d.text((x, y), ln, font=fb if ln.startswith("■") else f, fill=t["text"])
        y += P(17 + 5 + 4) if ln else P(12)
    return y


def screen_minutes():
    """4 枚目: 議事録の形にした全文"""
    t = LIGHT
    im, d = canvas(t)
    status_bar(d, t)
    y = nav_bar(d, t, "12月16日 10:00")
    detail_body(d, t, y + P(20), "議事録", "10:00・議事録・48分", MINUTES)
    action_bar(im, t)
    return im


def screen_restyle():
    """5 枚目: 履歴の全文から「形を変える」"""
    t = LIGHT
    im, d = canvas(t)
    status_bar(d, t)
    y = nav_bar(d, t, "12月18日 18:40")
    detail_body(d, t, y + P(20), "おまかせ", "18:40・おまかせ・32秒",
                "来週の出張の持ち物です。ノートパソコンと充電器、名刺を多めに持っていきます。新幹線の切符は前日までに受け取り、ホテルの予約も確認しておきます。")
    boxes = action_bar(im, t)
    d = ImageDraw.Draw(im, "RGBA")
    # 「形を変える」のメニュー（ボタンの上に開く）
    items = ["箇条書き", "要約", "議事録", "メール", "原文に戻す"]
    rh = P(46)
    mw = P(250)
    bx1 = boxes[2][2]
    mx1 = bx1
    mx0 = mx1 - mw
    my1 = boxes[2][1] - P(10)
    my0 = my1 - rh * len(items)
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle((mx0, my0 + P(6), mx1, my1 + P(6)), radius=P(14), fill=(0, 0, 0, 70))
    comp(im, sh.filter(ImageFilter.GaussianBlur(P(14))))
    d = ImageDraw.Draw(im, "RGBA")
    d.rounded_rectangle((mx0, my0, mx1, my1), radius=P(14), fill=(250, 249, 246, 255), outline=t["stroke"], width=1)
    f = font(17)
    for i, it in enumerate(items):
        yy = my0 + i * rh
        if it == "メール":
            d.rectangle((mx0, yy, mx1, yy + rh), fill=(232, 230, 224, 255))
        if i:
            d.line((mx0, yy, mx1, yy), fill=t["stroke"], width=1)
        d.text((mx0 + P(16), yy + rh / 2), it, font=f, fill=t["text"], anchor="lm")
    return im


def screen_keyboard():
    """3 枚目: メモで KoeStyle キーボードから入れたところ"""
    t = LIGHT
    paper = (255, 255, 255, 255)
    im = Image.new("RGB", (SW, SH), paper[:3])
    d = ImageDraw.Draw(im, "RGBA")
    status_bar(d, LIGHT)
    note_accent = (200, 140, 0, 255)
    y = P(TOP) + P(22)
    ic_chev(d, P(22), y, note_accent, 18, left=True)
    d.text((P(34), y), "メモ", font=font(17), fill=note_accent, anchor="lm")
    d.text((SW - P(20), y), "完了", font=font(17, 600), fill=note_accent, anchor="rm")
    y = P(TOP) + P(70)
    d.text((P(20), y), "来週の出張の持ち物", font=font(28, 700), fill=(20, 20, 22, 255))
    y += P(48)
    y = text_lines(d, P(20), y, "ノートパソコンと充電器、名刺を多めに持っていきます。新幹線の切符は前日までに受け取り、ホテルの予約も確認しておきます。",
                   font(17), (20, 20, 22, 255), SW - P(40), P(26))
    d.rectangle((P(20), y + P(2), P(20) + P(2), y + P(24)), fill=note_accent)
    # キーボード（純正に近い色と大きさ）
    kb_top = SH - P(34) - P(46) - P(216) - P(48)
    kb = (209, 211, 217, 255)
    d.rectangle((0, kb_top, SW, SH), fill=kb)
    # KoeBar
    bh = P(38)
    by = kb_top + P(5)
    tc = (20, 20, 22, 255)
    x = P(8)
    f = font(15, 600)
    w = P(12) + P(12) + P(5) + tw(d, "おまかせ", f) + P(5) + P(10) + P(12)
    capsule(d, (x, by, x + w, by + bh), (0, 0, 0, 23))
    ic_wand(d, x + P(12) + P(6), by + bh / 2, tc, 12)
    d.text((x + P(12) + P(12) + P(5), by + bh / 2), "おまかせ", font=f, fill=tc, anchor="lm")
    ic_chev_down(d, x + w - P(12) - P(5), by + bh / 2, (20, 20, 22, 140), 10)
    x += w + P(4)
    ic_clock(d, x + bh / 2, by + bh / 2, tc, 16)
    x += bh + P(4)
    ic_clipboard(d, x + bh / 2, by + bh / 2, tc, 16)
    # KoeStyle の録音ボタン（水色から紫のグラデーションの丸）
    rx = SW - P(8) - bh
    grad = Image.new("RGBA", (bh, bh))
    gd = ImageDraw.Draw(grad)
    for yy in range(bh):
        s = yy / max(1, bh - 1)
        c0, c1 = (51, 178, 255), (102, 76, 242)
        gd.line((0, yy, bh, yy), fill=tuple(int(c0[i] * (1 - s) + c1[i] * s) for i in range(3)) + (255,))
    m = Image.new("L", (bh, bh), 0)
    ImageDraw.Draw(m).ellipse((0, 0, bh - 1, bh - 1), fill=255)
    im.paste(grad, (rx, by), m)
    d = ImageDraw.Draw(im, "RGBA")
    gcx, gcy = rx + bh / 2, by + bh / 2
    u = bh * 0.28
    d.line((gcx - u * 0.75, gcy - u * 0.75, gcx - u * 0.75, gcy + u * 0.75), fill=(255, 255, 255, 255), width=max(3, P(2.6)))
    for k, rr in enumerate([0.35, 0.7, 1.05]):
        d.arc((gcx - u * rr - u * 0.2, gcy - u * rr, gcx + u * rr - u * 0.2, gcy + u * rr), -50, 50, fill=(255, 255, 255, 255), width=max(3, P(2.4)))
    # キー（4 段 × 5 列のフリック）
    top = by + bh + P(10)
    kh = P(46)
    gapx, gapy = P(6), P(10)
    side = P(70)
    mid = (SW - P(6) * 2 - side * 2 - gapx * 4) / 3
    cols = [P(6), P(6) + side + gapx, P(6) + side + gapx * 2 + mid, P(6) + side + gapx * 3 + mid * 2, P(6) + side + gapx * 4 + mid * 3]
    widths = [side, mid, mid, mid, side]
    rows = [["→", "あ", "か", "さ", "⌫"], ["↺", "た", "な", "は", "空白"], ["ABC", "ま", "や", "ら", "改行"], ["☺", "^^", "わ", "、。?!", None]]
    light_key, dark_key = (255, 255, 255, 255), (171, 177, 186, 255)
    for r, row in enumerate(rows):
        for c, k in enumerate(row):
            if k is None:
                continue
            x0 = cols[c]
            y0 = top + r * (kh + gapy)
            h = kh if not (c == 4 and r == 2) else kh * 2 + gapy
            fill = light_key if 1 <= c <= 3 else dark_key
            sh = (137, 138, 141, 255)
            d.rounded_rectangle((x0, y0 + P(1), x0 + widths[c], y0 + h + P(1)), radius=P(6), fill=sh)
            d.rounded_rectangle((x0, y0, x0 + widths[c], y0 + h), radius=P(6), fill=fill)
            kx, ky = x0 + widths[c] / 2, y0 + h / 2
            if k == "⌫":
                ic_delete(d, kx, ky, tc, 22)
            elif k == "↺":
                ic_undo(d, kx, ky, tc, 18)
            elif k == "☺":
                rr = P(10)
                d.ellipse((kx - rr, ky - rr, kx + rr, ky + rr), outline=tc, width=max(2, P(1.5)))
                d.arc((kx - rr * 0.55, ky - rr * 0.5, kx + rr * 0.55, ky + rr * 0.55), 20, 160, fill=tc, width=max(2, P(1.5)))
            else:
                ff = font(24) if len(k) == 1 else font(15)
                d.text((kx, ky), k, font=ff, fill=tc, anchor="mm")
    # 地球儀とホームインジケーター
    ic_globe(d, P(36), SH - P(34) - P(6), (60, 60, 67, 255), 24)
    d.rounded_rectangle((SW // 2 - P(70), SH - P(13), SW // 2 + P(70), SH - P(8)), radius=P(3), fill=(20, 20, 22, 255))
    return im


def screen_consent():
    """6 枚目: クラウドの AI を使う前の同意の画面（KoeCloudConsentView）"""
    t = LIGHT
    im, d = canvas(t)
    status_bar(d, t)
    y = P(TOP) + P(22)
    d.text((SW // 2, y), "外部の AI への送信", font=font(17, 600), fill=t["text"], anchor="mm")
    y = P(TOP) + P(44) + P(20)
    x = P(20)
    mw = SW - P(40)
    y = text_lines(d, x, y, "クラウドの AI を使うと、話した内容を KoeStyle の外にある AI サービスに送ります。送る前に、次の内容を確かめてください。同意したときだけ送ります。",
                   font(17), t["text"], mw, P(24))
    blocks = [
        ("送るもの", ic_doc_up, ["クラウドで文字起こしするとき: 録音した音声",
                                "クラウドで整形・要約するとき: 文字にした文章と、設定したテンプレート・追加の指示",
                                "名前・メールアドレス・Apple ID・連絡先・位置情報は送りません"]),
        ("送り先", ic_building, ["OpenAI, L.L.C.（米国）の AI サービス「OpenAI API」。文字起こしと整形・要約をします"]),
        ("同意しないとき・あとで変えるとき", ic_iphone, ["同意しなくても、文字起こしと整形・要約はこの iPhone の中でできます（外には送りません）",
                                                     "設定 →「プランを見る」→「クラウドの AI への送信」で、いつでも同意を取り消せます"]),
    ]
    fs = font(15)
    for title, icon, lines in blocks:
        y += P(22)
        icon(d, x + P(10), y + P(11), t["text"], 17)
        d.text((x + P(28), y + P(11)), title, font=font(17, 600), fill=t["text"], anchor="lm")
        y += P(22) + P(8)
        for ln in lines:
            d.text((x, y), "・", font=fs, fill=t["sub"])
            y = text_lines(d, x + P(16), y, ln, fs, t["text"], mw - P(16), P(21)) + P(4)
    # 下のボタン
    by = SH - P(34) - P(12) - P(50) * 2 - P(10)
    d.rectangle((0, by - P(12), SW, SH), fill=t["bg"])
    capsule(d, (P(20), by, SW - P(20), by + P(50)), t["idle"])
    d.text((SW // 2, by + P(25)), "同意して録音と文章を送る", font=font(17, 600), fill=(255, 255, 255, 255), anchor="mm")
    by += P(60)
    capsule(d, (P(20), by, SW - P(20), by + P(50)), alpha(t["idle"], 36))
    d.text((SW // 2, by + P(25)), "同意しない（この iPhone の中で使う）", font=font(17, 600), fill=t["idle"], anchor="mm")
    d.rounded_rectangle((SW // 2 - P(70), SH - P(13), SW // 2 + P(70), SH - P(8)), radius=P(3), fill=t["text"])
    return im


SCREENS = {
    "home_recording": screen_home_recording,
    "home_result": screen_home_result,
    "keyboard": screen_keyboard,
    "minutes": screen_minutes,
    "restyle": screen_restyle,
    "consent": screen_consent,
}

if __name__ == "__main__":
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else "app-screens"
    os.makedirs(out, exist_ok=True)
    for name, fn in SCREENS.items():
        fn().convert("RGB").save(os.path.join(out, f"{name}.png"))
    print("ok")
