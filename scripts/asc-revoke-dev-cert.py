#!/usr/bin/env python3
# koe-kb: GitHub の Mac が自動署名のために作った開発用の証明書（名前に Created via API）を取り消す。
# GitHub の Mac は使い捨てで、証明書の鍵は Mac と一緒に消えるので、残しても二度と使えず、Apple の上限まで溜まる。
# Intel の Mac（macos-26-intel）は毎回同じ機械として扱われ、前の回の証明書が残っていると「Revoke certificate」で署名が止まる。
# release.yml が、毎回の最後に since でこの回の分を、cleanup_old_ci_dev_certs を選んだときに ci-old で溜まった分を取り消す。
# 使い方: ASC_KEY_PATH / ASC_KEY_ID / ASC_ISSUER_ID を環境に入れて
#   scripts/asc-revoke-dev-cert.py 2026-12-15T00:05:00Z 2026-12-15T00:16:00Z
# 範囲は証明書の開始時刻（notBefore）で見る。Apple は開始時刻を発行の 8〜10 分ほど前にするので、
# 実行が始まった時刻の 10 分ほど前から、始まった時刻までを入れる（例: 00:17 開始の回 → 開始時刻 00:10）。
# 公開リポジトリのログに残るので、証明書の名前や ID は出さない（種類と作られた時刻だけ）。
# API キーで作られ（名前に Created via API）、範囲に入る開発用の証明書がちょうど 1 枚でなければ、何も取り消さずに止める。
import base64
import datetime
import json
import os
import subprocess
import sys
import time
import urllib.request


def b64(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def der_to_raw(der: bytes) -> bytes:
    """openssl の ECDSA 署名（DER）を JWT の r||s（64 バイト）に直す"""
    assert der[0] == 0x30
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    assert der[i] == 0x02
    lr = der[i + 1]
    r = der[i + 2:i + 2 + lr]
    i += 2 + lr
    assert der[i] == 0x02
    ls = der[i + 1]
    s = der[i + 2:i + 2 + ls]
    return r.lstrip(b"\0").rjust(32, b"\0") + s.lstrip(b"\0").rjust(32, b"\0")


def token() -> str:
    header = {"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}
    now = int(time.time())
    payload = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    signing = (b64(json.dumps(header, separators=(",", ":")).encode()) + "." +
               b64(json.dumps(payload, separators=(",", ":")).encode())).encode()
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", os.environ["ASC_KEY_PATH"]],
                         input=signing, capture_output=True, check=True).stdout
    return signing.decode() + "." + b64(der_to_raw(der))


def parse(s: str) -> datetime.datetime:
    return datetime.datetime.fromisoformat(s.replace("Z", "+00:00"))


def main() -> int:
    # 使い方は 3 つ（どれも「名前に Created via API」の開発用の証明書だけが対象。Xcode で作ったものと配布用には触らない）:
    #   LO HI         開始時刻が LO〜HI の 1 枚だけ（ちょうど 1 枚でなければ止める）
    #   since T       開始時刻が T 以降のものを全部（この回が作った分の片付け。3 枚以上なら止める）
    #   ci-old        API で作られた開発用の証明書を全部（GitHub の Mac が溜めた分の片付け）
    args = sys.argv[1:]
    if args[:1] == ["since"]:
        mode, lo, hi = "since", parse(args[1]), None
    elif args[:1] == ["ci-old"]:
        mode, lo, hi = "ci-old", None, None
    else:
        mode, lo, hi = "window", parse(args[0]), parse(args[1])
    auth = {"Authorization": "Bearer " + token()}

    def api(method: str, path: str):
        req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method, headers=auth)
        with urllib.request.urlopen(req) as r:
            body = r.read()
            return json.loads(body) if body else None

    certs = api("GET", "/v1/certificates?limit=200&fields[certificates]=certificateType,expirationDate,name,certificateContent")["data"]
    hits = []
    for c in certs:
        a = c["attributes"]
        if a["certificateType"] not in ("DEVELOPMENT", "IOS_DEVELOPMENT"):
            continue
        # 有効期間の始まり（notBefore）を証明書そのものから読む
        der = base64.b64decode(a["certificateContent"])
        out = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-startdate"],
                             input=der, capture_output=True, check=True).stdout.decode()
        start = datetime.datetime.strptime(out.strip().split("=", 1)[1], "%b %d %H:%M:%S %Y %Z").replace(tzinfo=datetime.timezone.utc)
        via_api = "Created via API" in (a.get("name") or "")
        if mode == "window":
            hit = via_api and lo <= start <= hi
        elif mode == "since":
            hit = via_api and start >= lo
        else:
            hit = via_api
        print(f'{a["certificateType"]:<16} 開始 {start:%Y-%m-%d %H:%M:%S}Z 期限 {parse(a["expirationDate"]):%Y-%m-%d %H:%M}Z'
              f' {"API で作成" if via_api else "Xcode などで作成"}{"  ← 取り消す" if hit else ""}')
        if hit:
            hits.append(c)
    if mode == "window" and len(hits) != 1:
        print(f"範囲に入る開発用の証明書が {len(hits)} 枚でした。何も取り消さずに止めます")
        return 1
    if mode == "since" and len(hits) > 2:
        print(f"この回の分にしては多い（{len(hits)} 枚）ので、何も取り消さずに止めます")
        return 1
    for c in hits:
        api("DELETE", "/v1/certificates/" + c["id"])
    print(f"開発用の証明書を {len(hits)} 枚取り消しました")
    return 0


if __name__ == "__main__":
    sys.exit(main())
