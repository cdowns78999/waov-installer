"""list-avatars.py  (WAOV widget, SEE AVATARS tiles, 2026-11-29)

Reads ONE public Google Drive folder ("WAOV Avatars", anyone with the link can view)
and prints a JSON list of its sub folders, one per avatar. The sub folder name IS the
tile title. No login, no API key, read only.

  python list-avatars.py <folder link or id> [--out avatars-drive.json]

Output: {"ok": true, "folder": "<id>", "avatars": [{"title": "", "id": "", "url": ""}]}
Codes:  I90 listed, E90 gdown missing, E91 bad link, E92 Drive refused, E93 no sub folders
"""
import json
import re
import sys


def fail(code, text):
    print(json.dumps({"ok": False, "code": code, "error": text}))
    sys.exit(1)


def folder_id(arg):
    arg = arg.strip()
    if re.fullmatch(r"[A-Za-z0-9_-]{20,}", arg):
        return arg
    m = re.match(r"^https://drive\.google\.com/drive/(?:u/\d+/)?folders/([A-Za-z0-9_-]{20,})", arg)
    if not m:
        fail("E91", "not a Google Drive folder link")
    return m.group(1)


def main():
    if len(sys.argv) < 2:
        fail("E91", "usage: list-avatars.py <folder link or id> [--out file]")
    fid = folder_id(sys.argv[1])
    out = None
    if "--out" in sys.argv:
        out = sys.argv[sys.argv.index("--out") + 1]
    try:
        import requests
        import gdown.download_folder  # noqa: F401
        m = sys.modules["gdown.download_folder"]
    except Exception:
        fail("E90", "gdown is not installed (pip install --user gdown)")
    try:
        sess = requests.Session()
        _, children = m._parse_embedded_folder_view(sess=sess, folder_id=fid, verify=True, timeout=30)
    except Exception as e:
        fail("E92", "Drive refused the folder (is it shared as anyone with the link?): " + str(e)[:160])
    avis = []
    for cid, name, ctype in children:
        if ctype == "application/vnd.google-apps.folder":
            avis.append({"title": name, "id": cid, "url": "https://drive.google.com/drive/folders/" + cid})
    avis.sort(key=lambda a: a["title"].lower())
    if not avis:
        fail("E93", "the folder has no avatar sub folders yet")
    res = {"ok": True, "code": "I90", "folder": fid, "avatars": avis}
    text = json.dumps(res, indent=1)
    if out:
        with open(out, "w", encoding="utf-8") as f:
            f.write(text)
    print(text)


if __name__ == "__main__":
    main()
