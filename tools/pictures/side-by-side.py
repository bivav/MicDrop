#!/usr/bin/env python3
"""Makes a page with every scene of both apps next to each other, for a person or an agent to compare.

Usage: side-by-side.py [<page.html>]      (without a name: .build/pictures/side-by-side.html)

Uses the pictures just drawn (.build/pictures), or the approved ones where there are none.
"""
import html
import json
import os
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
APPS = {"ios": "iPhone", "android": "Android"}


def folder(app):
    drawn = ROOT / ".build/pictures" / app
    if any(drawn.glob("*.png")):
        return drawn
    approved = sorted((ROOT / "shared/pictures").glob(f"{app}-*"), key=lambda path: int(path.name.rsplit("-", 1)[1]))
    return approved[-1] if approved else drawn


def main():
    page = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / ".build/pictures/side-by-side.html").resolve()
    page.parent.mkdir(parents=True, exist_ok=True)
    scenes = json.loads((ROOT / "shared/pictures/scenes.json").read_text())
    folders = {app: folder(app) for app in APPS}
    rows, missing = [], []
    for name in scenes["keyboard"] + scenes["app"]:
        cells = ""
        for app, title in APPS.items():
            picture = folders[app] / f"{name}.png"
            if picture.exists():
                cells += f'<figure><img src="{html.escape(os.path.relpath(picture, page.parent))}" alt=""><figcaption>{title}</figcaption></figure>'
            else:
                cells += f"<figure><p>No picture</p><figcaption>{title}</figcaption></figure>"
                missing.append(f"{title}: {name}")
        rows.append(f"<h2>{html.escape(name)}</h2><section>{cells}</section>")
    page.write_text(
        '<!doctype html><meta charset="utf-8"><title>MicDrop on both phones</title><style>'
        "body{font:16px system-ui;max-width:860px;margin:2em auto;background:#888;color:#111}"
        "section{display:flex;gap:16px}figure{margin:0;width:50%}img{width:100%}</style>"
        "<h1>MicDrop on both phones</h1>" + "".join(rows)
    )
    print(page)
    if missing:
        sys.exit("Missing:\n  " + "\n  ".join(missing))


if __name__ == "__main__":
    main()
