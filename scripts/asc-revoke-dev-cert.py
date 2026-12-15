#!/usr/bin/env python3
# koe-kb: GitHub の Mac が自動署名のために作った開発用の証明書を、作られた時刻の範囲で 1 枚だけ取り消す。
# Intel の Mac（macos-26-intel）は毎回同じ機械として扱われるため、前の回が作った証明書の秘密鍵が無く
# 「Revoke certificate」で署名が止まる。そのときに release.yml の revoke_dev_cert_window から使う。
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
    lo, hi = parse(sys.argv[1]), parse(sys.argv[2])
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
        hit = via_api and lo <= start <= hi
        print(f'{a["certificateType"]:<16} 開始 {start:%Y-%m-%d %H:%M:%S}Z 期限 {parse(a["expirationDate"]):%Y-%m-%d %H:%M}Z'
              f' {"API で作成" if via_api else "Xcode などで作成"}{"  ← 範囲内" if hit else ""}')
        if hit:
            hits.append(c)
    if len(hits) != 1:
        print(f"範囲に入る開発用の証明書が {len(hits)} 枚でした。何も取り消さずに止めます")
        return 1
    api("DELETE", "/v1/certificates/" + hits[0]["id"])
    print("範囲内の開発用の証明書を 1 枚取り消しました")
    return 0


if __name__ == "__main__":
    sys.exit(main())
