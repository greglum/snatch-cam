#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["ds-store==1.3.1", "mac-alias==2.2.2"]
# ///
"""Makes what the download's window looks like, from assets/dmg/background.html: assets/dmg/background.tiff (the picture,
at 1x and 2x) and assets/dmg/DS_Store (where Finder keeps a window's size, its picture and where the icons are).

Run it after changing the picture or the layout, and commit both files. scripts/release.sh only copies them, so that a
release needs neither uv nor a browser (nor Finder, which can't be scripted while the Mac is locked).
usage: scripts/dmg-window.py        needs uv and agent-browser
"""
import os, pathlib, subprocess, tempfile
from ds_store import DSStore
from mac_alias import Alias

HERE = pathlib.Path(__file__).resolve().parent.parent / "assets/dmg"
VOLUME = "Install Snatch Cam"   # as in scripts/release.sh
WIDTH, HEIGHT = 660, 460      # as the picture; its last 56 points are only stripes, which Finder's own bars may cover
TITLE_BAR = 32
ICON, APP, FOLDER = 128, (154, 232), (506, 232)

def run(*a): subprocess.run([str(x) for x in a], check=True, stdout=subprocess.DEVNULL)

with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp)
    browser = ["agent-browser", "--session", "dmg-window"]
    subprocess.run([*browser, "close"], capture_output=True)
    run(*browser, "--allow-file-access", "open", (HERE / "background.html").as_uri())
    for scale in (1, 2):
        run(*browser, "set", "viewport", 660, 460, scale)
        run(*browser, "wait", 500)
        run(*browser, "screenshot", tmp / f"{scale}x.png")
        run("sips", "-s", "dpiWidth", 72 * scale, "-s", "dpiHeight", 72 * scale, tmp / f"{scale}x.png")
    run(*browser, "close")
    run("tiffutil", "-cathidpicheck", tmp / "1x.png", tmp / "2x.png", "-out", HERE / "background.tiff")

    # The picture is stored as a reference to a file on a volume of this name, so there has to be one.
    (tmp / "root/.background").mkdir(parents=True)
    run("cp", HERE / "background.tiff", tmp / "root/.background/background.tiff")
    run("hdiutil", "create", "-volname", VOLUME, "-srcfolder", tmp / "root", "-fs", "HFS+", "-format", "UDRW", tmp / "w.dmg")
    mounted = pathlib.Path("/Volumes") / VOLUME
    if mounted.exists(): raise SystemExit(f"eject the volume {VOLUME} first")
    run("hdiutil", "attach", "-nobrowse", tmp / "w.dmg")
    try:
        alias = Alias.for_file(str(mounted / ".background/background.tiff"))
    finally:
        run("hdiutil", "detach", mounted)

    out = tmp / "DS_Store"
    with DSStore.open(str(out), "w+") as d:
        d["."]["vSrn"] = ("long", 1)
        d["."]["bwsp"] = {"ShowStatusBar": False, "ShowToolbar": False, "ShowTabView": False, "ShowPathbar": False, "ShowSidebar": False,
                          "ContainerShowSidebar": False, "PreviewPaneVisibility": False, "SidebarWidth": 0,
                          "WindowBounds": f"{{{{300, 260}}, {{{WIDTH}, {HEIGHT + TITLE_BAR}}}}}"}
        d["."]["icvp"] = {"viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": alias.to_bytes(),
                          "backgroundColorRed": 0.055, "backgroundColorGreen": 0.07, "backgroundColorBlue": 0.082,
                          "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "arrangeBy": "none", "showIconPreview": True,
                          "showItemInfo": False, "labelOnBottom": True, "textSize": 13.0, "iconSize": float(ICON), "scrollPositionX": 0.0, "scrollPositionY": 0.0}
        d["."]["icvl"] = ("type", "icnv")
        d["Snatch Cam.app"]["Iloc"] = APP
        d["Applications"]["Iloc"] = FOLDER
        # Below the window, for people whose Finder shows hidden files.
        d[".background"]["Iloc"] = (154, 800); d[".DS_Store"]["Iloc"] = (506, 800)
    (HERE / "DS_Store").write_bytes(out.read_bytes())
print("made assets/dmg/background.tiff and assets/dmg/DS_Store")
