# 広告風のスクリーンショットの土台（電話の中の画面の見本）。make_ad_shots.py が読み込んで使う。
# 単体で動かすと、落ち着いた版の 6 枚を出力先（引数、既定は ./base-shots）に書き出す。
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import os, sys
W,H=1320,2868
FONT=os.environ.get("KOE_FONT", os.path.expanduser("~/fonts/NotoSansJP-VF.ttf"))
def F(s): return ImageFont.truetype(FONT,s)
LIGHT=dict(bg=(244,241,234),surface=(251,250,246),text=(22,23,27),sub=(94,90,82),ter=(110,105,95),stroke=(22,23,27,26),idle=(0,128,184),rec=(200,69,45),ink=(22,23,27),inkline=(0,128,184),ok=(46,125,91))
DARK=dict(bg=(23,23,26),surface=(34,34,38),text=(237,234,227),sub=(168,163,152),ter=(143,138,128),stroke=(255,255,255,26),idle=(92,200,238),rec=(232,102,78),ink=(237,234,227),inkline=(23,23,26),ok=(92,199,154))

def bold(d,xy,t,f,fill,anchor="la",w=2):
    d.text(xy,t,font=f,fill=fill,anchor=anchor,stroke_width=w,stroke_fill=fill)

def wrap(d,t,f,maxw):
    lines=[];cur=""
    for ch in t:
        if ch=="\n": lines.append(cur);cur="";continue
        if d.textlength(cur+ch,font=f)>maxw: lines.append(cur);cur=ch
        else: cur+=ch
    if cur: lines.append(cur)
    return lines

def text_block(d,x,y,t,f,fill,maxw,lh):
    for ln in wrap(d,t,f,maxw):
        d.text((x,y),ln,font=f,fill=fill); y+=lh
    return y

def frame(theme,head,sub):
    im=Image.new("RGB",(W,H),theme["bg"]); d=ImageDraw.Draw(im)
    # headline
    y=200
    for ln in head.split("\n"):
        bold(d,(W//2,y),ln,F(104),theme["text"],"ma",3); y+=140
    d.text((W//2,y+20),sub,font=F(52),fill=theme["sub"],anchor="ma")
    # phone
    px,py,pw,ph=170,y+150,980,H-(y+150)+200
    sh=Image.new("RGBA",(W,H),(0,0,0,0)); sd=ImageDraw.Draw(sh)
    sd.rounded_rectangle((px-6,py+18,px+pw+6,py+ph),radius=150,fill=(0,0,0,70))
    sh=sh.filter(ImageFilter.GaussianBlur(30)); im.paste(sh,(0,0),sh); d=ImageDraw.Draw(im)
    d.rounded_rectangle((px-22,py-22,px+pw+22,py+ph),radius=160,fill=(28,28,31),outline=(90,90,96),width=4)
    d.rounded_rectangle((px,py,px+pw,py+ph),radius=140,fill=theme["bg"])
    d.rounded_rectangle((px+pw//2-120,py+30,px+pw//2+120,py+100),radius=35,fill=(10,10,12))
    d.text((px+90,py+48),"9:41",font=F(40),fill=theme["text"])
    return im,d,(px,py,pw,ph)

def card(d,box,theme,r=40):
    d.rounded_rectangle(box,radius=r,fill=theme["surface"],outline=theme["sub"],width=1)

def mark_header(d,s,theme,title="KoeStyle"):
    px,py,pw,ph=s
    bold(d,(px+70,py+170),title,F(60),theme["text"],w=1)
    d.text((px+70,py+250),"話して、整えて、入力する",font=F(34),fill=theme["sub"])
    d.ellipse((px+pw-140,py+170,px+pw-70,py+240),outline=theme["sub"],width=3)

def ink_button(d,cx,cy,theme,rec=False,label="タップして話す"):
    r=150
    col=theme["rec"] if rec else theme["ink"]
    d.ellipse((cx-r,cy-r,cx+r,cy+r),fill=col)
    if rec:
        d.rounded_rectangle((cx-40,cy-40,cx+40,cy+40),radius=10,fill=theme["surface"])
    else:
        for i,h in enumerate([40,90,130,90,40]):
            x=cx-80+i*40
            d.rounded_rectangle((x-9,cy-h//2,x+9,cy+h//2),radius=9,fill=theme["inkline"])
    d.text((cx,cy+r+50),label,font=F(36),fill=theme["sub"],anchor="ma")

def shot1():
    t=LIGHT; im,d,s=frame(t,"話すだけで、\n整った日本語に","音声入力で、句読点も言いよどみも自動で")
    px,py,pw,ph=s; mark_header(d,s,t)
    # before bubble
    y=py+360
    d.text((px+70,y),"話した声",font=F(32),fill=t["ter"]); y+=55
    card(d,(px+60,y,px+pw-60,y+200),t)
    text_block(d,px+100,y+35,"えーと、明日の会議なんですけど、あの、資料は午前中に送るので、確認お願いします",F(38),t["ter"],pw-200,54)
    y+=240
    d.text((px+pw//2,y),"↓",font=F(60),fill=t["idle"],anchor="ma"); y+=90
    d.text((px+70,y),"整った文",font=F(32),fill=t["idle"]); y+=55
    card(d,(px+60,y,px+pw-60,y+330),t)
    text_block(d,px+100,y+40,"明日の会議の資料は、午前中にお送りします。ご確認をお願いします。",F(46),t["text"],pw-200,70)
    d.text((px+pw-100,y+260),"コピー済み",font=F(32),fill=t["ok"],anchor="ra")
    ink_button(d,px+pw//2,py+ph-620,t)
    return im

def shot2():
    t=LIGHT; im,d,s=frame(t,"どのアプリでも、\n声で入力","キーボードのマイクから文字起こし")
    px,py,pw,ph=s
    bold(d,(px+70,py+170),"メモ",F(56),t["text"],w=1)
    text_block(d,px+70,py+290,"来週の出張の持ち物\n",F(46),t["text"],pw-140,70)
    text_block(d,px+70,py+380,"ノートパソコンと充電器、名刺を多めに。新幹線の切符は前日までに受け取っておく。",F(44),t["text"],pw-140,68)
    d.rectangle((px+70+0,py+590,px+74,py+650),fill=t["idle"])
    # keyboard
    ky=py+ph-1250
    d.rectangle((px,ky,px+pw,py+ph),fill=(214,211,204))
    # top bar
    d.text((px+60,ky+40),"候補",font=F(34),fill=(90,90,90))
    cx,cy=px+pw-110,ky+65
    d.ellipse((cx-60,cy-60,cx+60,cy+60),fill=t["ink"])
    for i,h in enumerate([20,44,64,44,20]):
        x=cx-32+i*16; d.rounded_rectangle((x-5,cy-h//2,x+5,cy+h//2),radius=5,fill=t["inkline"])
    d.ellipse((cx-80,cy-80,cx+80,cy+80),outline=t["idle"],width=6)
    keys=[["→","あ","か","さ","削除"],["戻す","た","な","は","空白"],["ABC","ま","や","ら","改行"],["絵文字","^^","わ","、。?!",""]]
    kw=(pw-6*18)//5; khgt=170
    for r,row in enumerate(keys):
        for c,k in enumerate(row):
            if r==3 and c==4: continue
            x0=px+18+c*(kw+18); y0=ky+160+r*(khgt+20)
            h=khgt if not (c==4 and r==2) else khgt*2+20
            d.rounded_rectangle((x0,y0,x0+kw,y0+h),radius=18,fill=(255,255,255) if 1<=c<=3 else (190,186,178))
            d.text((x0+kw//2,y0+h//2),k,font=F(56 if len(k)==1 else 38),fill=(20,20,20),anchor="mm")
    return im

def bullets(d,x,y,title,items,t,maxw):
    bold(d,(x,y),title,F(42),t["text"],w=1); y+=70
    for it in items:
        d.text((x,y),"・",font=F(38),fill=t["idle"])
        y=text_block(d,x+46,y,it,F(38),t["text"],maxw-46,56)+14
    return y+20

def shot3():
    t=LIGHT; im,d,s=frame(t,"長い会議も、\n議事録と要約に","要点・決まったこと・やることに整理")
    px,py,pw,ph=s
    d.text((px+70,py+175),"< 履歴",font=F(40),fill=t["idle"])
    bold(d,(px+70,py+260),"定例ミーティング",F(54),t["text"],w=1)
    d.text((px+70,py+340),"12月16日 10:00 ・ 48分 ・ 議事録",font=F(32),fill=t["sub"])
    card(d,(px+50,py+410,px+pw-50,py+ph-260),t)
    y=py+460; x=px+100; mw=pw-200
    y=bullets(d,x,y,"要点",["新機能の公開は1月中旬を目標にする","問い合わせは先月より2割減った"],t,mw)
    y=bullets(d,x,y,"決まったこと",["テスト版を来週から社内で配る","説明資料は山田さんが作る"],t,mw)
    y=bullets(d,x,y,"やること",["田中：テスト版の配布手順をまとめる（金曜まで）","佐藤：アンケートの項目を見直す"],t,mw)
    return im

def shot4():
    t=LIGHT; im,d,s=frame(t,"あとから\n箇条書きやメールに","履歴から、何度でも形を変えられる")
    px,py,pw,ph=s
    bold(d,(px+70,py+180),"履歴",F(60),t["text"],w=1)
    d.rounded_rectangle((px+60,py+280,px+pw-60,py+370),radius=30,fill=t["surface"])
    d.text((px+110,py+300),"検索",font=F(38),fill=t["ter"])
    y=py+410
    items=[("今日 9:12","明日の会議の資料は、午前中にお送りします。ご確認をお願いします。"),("昨日 18:40","来週の出張の持ち物。ノートパソコンと充電器、名刺を多めに。")]
    for tm,tx in items:
        card(d,(px+60,y,px+pw-60,y+230),t)
        d.text((px+100,y+30),tm,font=F(30),fill=t["ter"])
        text_block(d,px+100,y+80,tx,F(38),t["text"],pw-220,54); y+=260
    # sheet
    sy=py+ph-1180
    d.rounded_rectangle((px,sy,px+pw,py+ph),radius=60,fill=t["surface"],outline=t["sub"],width=1)
    d.rounded_rectangle((px+pw//2-60,sy+24,px+pw//2+60,sy+36),radius=6,fill=t["ter"])
    bold(d,(px+70,sy+80),"形を変える",F(48),t["text"],w=1)
    opts=["箇条書き","要約","議事録","メール","原文に戻す"]
    y=sy+180
    for i,o in enumerate(opts):
        sel=(o=="メール")
        d.rounded_rectangle((px+60,y,px+pw-60,y+120),radius=30,fill=t["idle"] if sel else t["bg"])
        d.text((px+110,y+60),o,font=F(42),fill=(255,255,255) if sel else t["text"],anchor="lm")
        y+=140
    return im

def shot5():
    t=DARK; im,d,s=frame(t,"声も文章も、\niPhoneの中で","標準は端末内で文字起こし。ダークにも対応")
    px,py,pw,ph=s; mark_header(d,s,t)
    card(d,(px+60,py+360,px+pw-60,py+720),t)
    d.text((px+100,py+395),"最新",font=F(32),fill=t["ter"])
    text_block(d,px+100,py+450,"今日は午後から雨の予報なので、傘を持って出かけます。",F(46),t["text"],pw-200,70)
    d.text((px+pw-100,py+650),"iPhone の中で処理",font=F(30),fill=t["ok"],anchor="ra")
    # privacy chip
    d.rounded_rectangle((px+120,py+800,px+pw-120,py+900),radius=50,outline=t["idle"],width=3)
    d.text((px+pw//2,py+850),"声と文章は外に送りません",font=F(38),fill=t["idle"],anchor="mm")
    ink_button(d,px+pw//2,py+ph-640,t,rec=True,label="録音中")
    return im

def shot6():
    t=LIGHT; im,d,s=frame(t,"3つの手順で、\nすぐ使える","キーボードの追加まで画面が案内")
    px,py,pw,ph=s
    bold(d,(px+70,py+190),"KoeStyle をキーボードに追加",F(50),t["text"],w=1)
    text_block(d,px+70,py+280,"3つ済ませると、どのアプリでも声で入力できます。",F(38),t["sub"],pw-140,56)
    steps=[("声を文字にしてみる","ホームの丸いボタンを押して話すと、文字になります。",True),("キーボードに追加","設定アプリの「キーボード」で KoeStyle をオンにします。",True),("フルアクセスを許可","文字にした結果を入力欄に入れるのに使います。",False)]
    y=py+430
    for i,(ti,de,done) in enumerate(steps):
        card(d,(px+60,y,px+pw-60,y+300),t)
        cx,cy=px+150,y+90
        d.ellipse((cx-45,cy-45,cx+45,cy+45),fill=t["ok"] if done else t["bg"],outline=t["ok"] if done else t["sub"],width=3)
        d.text((cx,cy),"✓" if done else str(i+1),font=F(44),fill=(255,255,255) if done else t["text"],anchor="mm")
        bold(d,(px+230,y+60),ti,F(44),t["text"],w=1)
        text_block(d,px+230,y+130,de,F(34),t["sub"],pw-340,50)
        y+=330
    d.text((px+pw//2,y+30),"2 / 3 済み",font=F(38),fill=t["sub"],anchor="ma")
    d.rounded_rectangle((px+100,y+120,px+pw-100,y+250),radius=65,fill=t["idle"])
    d.text((px+pw//2,y+185),"設定アプリを開く",font=F(44),fill=(255,255,255),anchor="mm")
    return im

# --- 出力 ---
out=sys.argv[1] if len(sys.argv)>1 else "base-shots"
os.makedirs(out, exist_ok=True)
ims=[shot1(),shot2(),shot3(),shot4(),shot5(),shot6()]
for i,im in enumerate(ims,1):
    im.save(f"{out}/koestyle-ss{i}.png")
# contact sheet
tw=440; th=int(H*tw/W); gap=40
sheet=Image.new("RGB",(gap+6*(tw+gap),th+2*gap+60),(255,255,255)); sd=ImageDraw.Draw(sheet)
for i,im in enumerate(ims):
    x=gap+i*(tw+gap); sheet.paste(im.resize((tw,th),Image.LANCZOS),(x,gap))
    sd.text((x+tw//2,gap+th+15),f"{i+1}",font=F(40),fill=(60,60,60),anchor="ma")
sheet.save(f"{out}/koestyle-ss-all.png")
print("ok")
