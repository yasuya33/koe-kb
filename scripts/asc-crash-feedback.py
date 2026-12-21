#!/usr/bin/env python3
# koe-kb: TestFlight のクラッシュの報告（テスターが「フィードバックを送信」したもの）と、
# ビルドごとの診断（ハング・起動の遅さ・書き込み）を App Store Connect API から集めて 1 つの JSON にする。
# 公開リポジトリのログに中身を出さないよう、件数だけ表示し、本体は暗号化してから成果物にする（diag-crashes.yml）。
# 使い方: ASC_KEY_PATH / ASC_KEY_ID / ASC_ISSUER_ID を環境に入れて scripts/asc-crash-feedback.py out.json
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
import importlib.util
spec = importlib.util.spec_from_file_location("ascrev", os.path.join(os.path.dirname(__file__), "asc-revoke-dev-cert.py"))
ascrev = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ascrev)

BUNDLE = "com.koestyle"


def main() -> int:
    out_path = sys.argv[1]
    auth = {"Authorization": "Bearer " + ascrev.token()}
    report = {"errors": []}

    def api(path: str):
        url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
        req = urllib.request.Request(url, headers=auth)
        try:
            with urllib.request.urlopen(req) as r:
                return json.loads(r.read() or b"null")
        except urllib.error.HTTPError as e:
            report["errors"].append({"path": path[:200], "status": e.code, "body": e.read()[:2000].decode("utf-8", "replace")})
            print(f"HTTP {e.code} for {path.split('?')[0]}")
            return None

    apps = api("/v1/apps?filter[bundleId]=" + BUNDLE)
    if not apps or not apps["data"]:
        print("app not found")
        json.dump(report, open(out_path, "w"))
        return 0
    app_id = apps["data"][0]["id"]

    # ビルド（新しい順）
    builds = api(f"/v1/builds?filter[app]={app_id}&sort=-uploadedDate&limit=15&include=preReleaseVersion&fields[builds]=version,uploadedDate,processingState&fields[preReleaseVersions]=version")
    report["builds"] = builds
    print("builds:", len((builds or {}).get("data", [])))

    # テスターのクラッシュの報告
    subs = []
    next_url = f"/v1/apps/{app_id}/betaFeedbackCrashSubmissions?limit=50&include=build&sort=-createdDate"
    while next_url and len(subs) < 200:
        page = api(next_url)
        if not page:
            break
        subs.extend(page.get("data", []))
        report.setdefault("crash_included", []).extend(page.get("included", []))
        next_url = page.get("links", {}).get("next")
    print("crash submissions:", len(subs))
    for s in subs[:40]:
        log = api(f"/v1/betaFeedbackCrashSubmissions/{s['id']}/crashLog")
        s["crashLog"] = (log or {}).get("data")
    report["crash_submissions"] = subs

    # スクリーンショット付きの報告（コメントだけ）
    shots = api(f"/v1/apps/{app_id}/betaFeedbackScreenshotSubmissions?limit=30&sort=-createdDate&include=build")
    report["screenshot_submissions"] = shots
    print("screenshot submissions:", len((shots or {}).get("data", [])))

    # ビルドごとの診断（ハング・起動・書き込み）
    diags = {}
    for b in (builds or {}).get("data", [])[:8]:
        sig = api(f"/v1/builds/{b['id']}/diagnosticSignatures?limit=50")
        if sig and sig.get("data"):
            for d in sig["data"][:10]:
                logs = api(f"/v1/diagnosticSignatures/{d['id']}/logs")
                d["logs"] = logs
            diags[b["attributes"]["version"]] = sig["data"]
    report["diagnostics"] = diags
    print("builds with diagnostics:", len(diags))

    json.dump(report, open(out_path, "w"), ensure_ascii=False)
    return 0


if __name__ == "__main__":
    sys.exit(main())
