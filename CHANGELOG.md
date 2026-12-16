# Changelog

Every release, newest first. `scripts/release.sh` takes a version's notes from here: they become the GitHub release, the website's changelog and what the app shows before it updates.

## 0.3.4 — 2026-12-15

- **Fixed on Intel Macs: screen recordings could stutter or hang in 0.3.3.** They are recorded in 8-bit again, with the corrected colors.
- **Fixed: Record could crash the app** when the Mac's video encoder was already in use.

## 0.3.3 — 2026-12-15

- **Fixed: screen recordings looked washed out.** Greys came out lighter than they were on the screen. They now match it.
- **Fixed: strong colors in screen recordings were off.** Red leaned towards orange and green was dull.

If you corrected for this in your editor, leave that out for new recordings. To fix the washed-out look in an older one, set its input gamma to Rec. 709, gamma 2.4.

## 0.3.2 — 2026-12-15

- **Fixed: the app could freeze for a few seconds at launch** while a connected drive woke up.

## 0.3.1 — 2026-12-15

- **Help when Screen Recording is on but doesn't work.** If you ran an older build of Snatch Cam, macOS can show it as allowed in System Settings and still refuse it. The Permissions window now says how to fix that.

## 0.3.0 — 2026-12-15

The first release you can download. It updates itself from here on.

- **Updates.** Snatch Cam checks for a new version once a day and asks before installing. Never during a take. Settings › Updates turns it off.
- **Monitoring off closes your devices.** The eye in the header (`⌘\`) now releases every camera, mic and screen while you are not recording, so the camera light goes out. Record still works.
- **Which monitor is this?** Hover a display in the sidebar and a red outline shows around it.
- **The Dock icon gets a red dot while recording**, and the idle menu bar icon no longer looks like a record light.
- **Usage statistics, with a switch.** Snatch Cam counts opens, takes and the features used, under a random ID: never names, recordings or transcripts. The first launch says so, with a switch, before any are sent; Settings › Privacy has it too. [What is sent](https://snatch.camera/privacy.html).
- **Runs on Intel Macs too**, with screen capture falling back to 8-bit where 10-bit isn't available.
- **Fixed: clips imported into the open take show up as angles at once**, not after you reopen it. An import also no longer waits on the guess of what kind of shot a clip is.
- **Fixed: a rare crash while syncing a camera card.** Reading a clip's sound could, once in a while, quit the app.
