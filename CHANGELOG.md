# Changelog

Every release, newest first. `scripts/release.sh` takes a version's notes from here: they become the GitHub release, the website's changelog and what the app shows before it updates.

## 0.3.13 — 2026-12-16

- Opened straight from the download, Snatch Cam now offers to move itself to Applications and reopen there. Until it is in Applications it can't be updated, and it didn't say so.
- The download has a proper window: drag, drop, roll.
- An agent that asks for several takes to be transcribed is no longer told that one still being recorded is queued. Thanks to @greglum.
- A source recorded as H.264 says 8-bit, which is what it is. It said 10-bit. Thanks to @greglum.

## 0.3.12 — 2026-12-16

Five more fixes by @greglum:

- **Fixed: the sharing icon could show beside the painted buttons** for the rest of a take, when the window's buttons moved a few points while it was being covered.
- **Fixed: searching for "title" found every take that has one.** It now finds the takes where you said it, or whose title has the word.
- When the title service answers with nothing, the take says so and offers Retry.
- Importing a clip again as another kind of shot also drops the old copy's note about its clock.
- Screen activity no longer gives a drag an end point in a window's movie when it ended over another window.

## 0.3.11 — 2026-12-16

- **Takes are easier to tell apart.** Each has a picture from its movie, its length and more of its title, and the open one is outlined. The list and the transcript now have headings.
- **Takes opens by itself after a project's first take**, so you see where it went.
- **The sidebar shows what will be recorded:** each movie's real size and frame rate with your settings. It showed what the display could do, which looked like the recording's size. That is now at the top of the source's settings.
- The docs, changelog and privacy pages on the website are plainer and easier to read.

## 0.3.10 — 2026-12-16

Five fixes by @greglum:

- **Fixed: a take could be left unfinished** when the AI agent that started it disconnected. `snatch mcp` now stops it properly.
- **Fixed: creating a project in a folder could overwrite a `project.json`** that Snatch couldn't read. It now refuses and leaves the file alone.
- Previewing a window that has been closed says so. It could show another window of the same app.
- `snatch activity --project NAME 3` works with the project before the take number.
- The amount of missing system audio is right when the output doesn't run at 48 kHz.

## 0.3.9 — 2026-12-16

- **Fixed: windows with transparent corners stuttered on Intel Macs.** They are now recorded as ProRes 4444 there, which those Macs can write fast enough. The files are big. On Apple silicon they are still HEVC.
- **Fixed: a thin line above the painted buttons** when the sharing icon is covered, mostly on displays that aren't Retina.
- The painted buttons are in the right place on macOS 26 too. They were about a pixel off.

## 0.3.8 — 2026-12-16

- **New: windows with transparent corners.** Click ⋯ next to a window and set **Corners** to **Transparent** to lay it over something else in your editor. The movie is then HEVC with alpha, in 8-bit. Not every editor reads that; DaVinci Resolve does.
- **New: cover the sharing icon.** macOS draws an icon over the red, yellow and green buttons of a window that is recorded. Set **Icon** to **Cover** in the same place and the buttons are painted back while recording.
- **New: hide Snatch Cam from its own recordings** of displays and areas, with a switch in Settings › Recording.
- **New: a manual.** Help › Snatch Cam Help (⌘?) opens it, at snatch.camera/docs.
- **Fixed: a window that was opened again could be mistaken for another** with the same app and title. Snatch Cam no longer guesses between them. Thanks to @greglum.
- **Fixed: importing could delete the original clip** if it was in a temporary folder. Thanks to @greglum.
- **Fixed: `--window none` could pick a window** with "none" in its title. Thanks to @greglum.
- **Fixed: `snatch record --out` saved screen activity even when it was turned off** or set to leave out titles.
- When a mic drops out, the take now says how much sound was really lost. Longer gaps were left out of it.

## 0.3.7 — 2026-12-16

- **New: each take of a screen also saves what was happening on it.** Which window was focused and where, what else was visible, clicks, drags, scrolling and the pointer, timed to the video. An editor, or an agent editing for you, can crop, zoom and cut from that. It never records what you type.
- It is on by default, window titles included, and stays in the take's folder. Settings › Screen activity turns it off or leaves the titles out.
- Agents can read it with the new tool `get_activity`, or with `snatch activity`. `snatch skill install` teaches them how to use it.

## 0.3.6 — 2026-12-16

- **Fixed: an interrupted take could be given up on** when its movie could not be opened for a moment, such as on a drive that was not ready yet. It is now tried again at the next launch. Thanks to @greglum.
- **Fixed: segments in the scrub bar could overlap** when one lay inside another. Thanks to @greglum.
- A MacBook's built-in mic is silent while the lid is closed. The app now says so, instead of giving no reason.
- `snatch` refuses an option that is given twice, where it used to take the second one for a name. Thanks to @greglum.

## 0.3.5 — 2026-12-16

- **New: record a single window, or an area of the screen.** Click **+ Area or window**, then click a window or drag over an area. Add as many as you like; each gets its own file. A window can be moved, covered or resized during the take.
- **Fixed: system audio could be silent or garbled.** It was silent when the sound output also has inputs (an audio interface, Loopback), and sharp with tiny gaps when the output did not run at 48 kHz. Changing the output or its sample rate during a take now works too.
- **Fixed: recording to an external drive always warned that there were 0 minutes left.**
- **Fixed: a double click on Record cancelled the take.**
- **Fixed: one bad frame from a camera could end its movie.**
- **Fixed: short freezes** while macOS worked out the free disk space, listed devices, or looked for interrupted takes.
- **Fixed: importing from a card used far too much memory,** and could line up a long clip wrongly with a short take.
- **Fixed: a mic on the second input was not transcribed.**
- Closing the window no longer cuts off transcriptions of another project or of imported clips.
- **Fixed: importing a clip again as another shot type could delete a copy you had edited.** Thanks to @greglum.
- **Fixed: an error from a custom transcription service could replace a transcript with an empty one.** Thanks to @greglum.
- Audio stays in place after a long dropout, also on a device whose clock is off. Thanks to @greglum.
- A camera or mic that sends nothing now says why, if macOS knows: in use by another app, lid closed, or disconnected.
- Sources can't be changed while a take is starting: they looked armed but were not recorded.
- Error reports leave out more names: of projects, and of cameras that were unplugged.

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
