#!/usr/bin/env python3
"""Builds the website into dist/site from site/, docs/ and CHANGELOG.md.
usage: build-site.py [--release VERSION | --no-release]

Without an option it asks GitHub what the latest release is: until there is one, the page offers no download.
"""
import html, json, os, pathlib, re, shutil, sys, urllib.error, urllib.request
import changelog, md

ROOT = pathlib.Path(__file__).parent.parent
REPO = "https://github.com/wesbos/snatch-cam"
DMG = f"{REPO}/releases/latest/download/Snatch-Cam.dmg"
# The docs (docs/NAME.md), in reading order, with the name each has in the docs menu. A page's title is its # heading,
# and its description (for search engines and link previews) the paragraph under that. The app's Help menu opens /docs/.
DOCS = [
    ("index", "Overview"),
    ("getting-started", "Getting started"),
    ("sources", "Sources"),
    ("takes", "Takes"),
    ("activity", "Screen activity"),
    ("transcripts", "Transcripts and titles"),
    ("importing", "Importing footage"),
    ("editing", "Editing the files"),
    ("cli", "The snatch command"),
    ("agents", "Agents (MCP)"),
    ("troubleshooting", "Troubleshooting"),
]
PAGE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<meta name="description" content="{description}">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{description}">
<meta property="og:image" content="https://snatch.camera/share.jpg">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="/icon.png">
<link rel="stylesheet" href="/style.css">
</head>
<body>
<header class="bar"><div class="wrap top"><a class="home" href="/"><img src="/icon.png" alt="" width="48" height="48"><span>Snatch Cam<small>// Rec</small></span></a>
<a href="/docs/">Docs</a><a href="/changelog.html">Changelog</a><a href="{repo}">GitHub</a><a class="hazard" href="/#install"><span>Get the app</span></a></div></header>
<main>{body}</main>
<footer><div class="wrap"><span class="by">Made by <a href="https://wesbos.com">Wes Bos</a></span><a href="/privacy.html">Privacy</a><a href="{repo}/issues">Report a problem</a><a href="{repo}/releases">All versions</a></div></footer>
</body>
</html>
"""

def latest():
    req = urllib.request.Request("https://api.github.com/repos/wesbos/snatch-cam/releases/latest", headers={"Accept": "application/vnd.github+json"})
    if os.environ.get("GITHUB_TOKEN"):
        req.add_header("Authorization", "Bearer " + os.environ["GITHUB_TOKEN"])
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.load(r)["tag_name"].removeprefix("v")
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise

def main():
    args = sys.argv[1:]
    if args[:1] == ["--release"] and len(args) == 2: version = args[1]
    elif args == ["--no-release"]: version = None
    elif not args: version = latest()
    else: sys.exit(__doc__)

    out = ROOT / "dist" / "site"
    shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
    for f in (ROOT / "site").iterdir():
        if f.is_dir(): shutil.copytree(f, out / f.name)
        elif f.suffix != ".html": shutil.copy(f, out)

    if version:
        download = f'<a class="button" href="{DMG}">Download for Mac</a>'
        note = f'<p class="small">Version {version}. Needs macOS 26 or later, on Apple silicon or Intel.</p>'
        install = (f'<li><a href="{DMG}">Download Snatch Cam</a> and open the file.</li><li>Drag Snatch Cam onto Applications, then open it from there.</li>'
                   "<li>Allow the camera, microphone and screen when macOS asks. Screen recording needs the app reopened once.</li>"
                   "<li>That's the last download. It checks for new versions once a day and asks before installing, never during a take.</li>")
    else:
        download = f'<a class="button" href="{REPO}#building">Build it from source</a>'
        note = '<p class="small">The first download is on its way. Needs macOS 26 or later.</p>'
        install = (f'<li>There is no download yet. Until there is, <a href="{REPO}#building">build it from source</a> with Xcode 26.</li>'
                   f'<li>To hear about the first release, choose Watch › Custom › Releases <a href="{REPO}">on GitHub</a>.</li>')
    about = "A Mac recorder that captures every screen, camera and mic at once, each to its own synced file."
    def write(name, title, description, body):
        (out / name).parent.mkdir(parents=True, exist_ok=True)
        (out / name).write_text(PAGE.format(title=title, description=description, body=body, repo=REPO))
    write("index.html", "Snatch Cam: record every screen, camera and mic at once", about,
          (ROOT / "site/index.html").read_text().replace("{{download}}", download).replace("{{note}}", note).replace("{{install}}", install))
    write("privacy.html", "Privacy · Snatch Cam", "What Snatch Cam sends, and how to switch it off.", f'<div class="wrap">{(ROOT / "site/privacy.html").read_text()}</div>')

    # Only versions people can get: notes for the next one are in the file before it is out.
    num = lambda v: tuple(map(int, v.split(".")))
    shown = [r for r in changelog.versions((ROOT / "CHANGELOG.md").read_text()) if version and num(r[0]) <= num(version)]
    body = "".join(f'<h2 id="v{v}">{v}{f"<time>{d}</time>" if d else ""}</h2>{md.to_html(b)}' for v, d, b in shown) or "<p>No releases yet.</p>"
    write("changelog.html", "Changelog · Snatch Cam", "Every Snatch Cam release.", f'<div class="wrap"><article class="doc"><h1>Changelog</h1>{body}</article></div>')

    # Each doc gets the list of all of them beside it, and a link on to the next one.
    href = lambda name: "/docs/" if name == "index" else f"/docs/{name}.html"
    current = ' aria-current="page"'
    found = sorted(f.stem for f in (ROOT / "docs").glob("*.md"))
    if found != sorted(n for n, _ in DOCS): sys.exit(f"docs/ has {found}, but DOCS in build-site.py lists {sorted(n for n, _ in DOCS)}")
    overview = (ROOT / "docs/index.md").read_text()
    if missing := [n for n, _ in DOCS[1:] if f"({n}.md)" not in overview]: sys.exit(f"docs/index.md does not link to {missing}")
    for i, (name, label) in enumerate(DOCS):
        text = (ROOT / "docs" / f"{name}.md").read_text()
        menu = "".join(f'<li><a href="{href(n)}"{current if n == name else ""}>{l}</a></li>' for n, l in DOCS)
        after = DOCS[i + 1] if i + 1 < len(DOCS) else None
        pager = f'<p class="next"><a href="{href(after[0])}">Next: {after[1]}</a></p>' if after else ""
        title = "Docs · Snatch Cam" if name == "index" else f"{md.title(text)} · Snatch Cam docs"
        write(f"docs/{name}.html", html.escape(title), html.escape(md.lead(text)),
              f'<div class="wrap docs"><nav class="toc" aria-label="Docs"><ul>{menu}</ul></nav>'
              f'<article class="doc">{md.to_html(text, lead=True)}{pager}</article></div>')
    print(f"built dist/site ({'version ' + version if version else 'no release yet'})")

main()
