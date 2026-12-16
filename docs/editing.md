# Editing the files

Snatch Cam's files are ordinary movies and WAVs. They all start at the same moment and carry the same timecode, so an editor can line them up for you.

## What you get

- A `.mov` for each display, window, area and camera. They are HEVC unless you chose H.264 or ProRes in [a source's settings](sources.md).
- A `.wav` for each mic and for the system audio: 48 kHz, 24-bit Broadcast WAV.
- Each movie also carries the audio you chose for it, so it plays and edits on its own. By default that is all of it, one track per source.

Every file in a take starts at exactly the same moment. You can put them all on a timeline at zero and they line up.

## Timecode

Each movie has a timecode track, and each WAV has the same start time in its Broadcast WAV header. The timecode is the time of day when the take started, such as `14:22:10:05`. The take's `take.json` has it too.

The timecode counts frames at the frame rate of the take's first screen or camera, without drop frame.

## In DaVinci Resolve

1. Drag the take's folder into the Media Pool.
1. Select the take's files.
1. Right-click and choose **Create New Multicam Clip Using Selected Clips…**.
1. Set **Angle Sync** to **Timecode**, and click **Create**.

Or put the files on a timeline yourself: they all start at the same point, so line up their first frames. Premiere Pro and Final Cut Pro can also make a multicam clip synced by timecode.

## Frame rates

Screens are recorded at a steady 30 fps by default, or 60 if you choose. When nothing on the screen moves, the last frame is repeated, so the frame rate never drops.

Many cameras run at 29.97 or 59.94 fps rather than 30 or 60. When your first camera does, Snatch Cam records the screens at the matching rate too: 30 becomes 29.97, and 60 becomes 59.94. Set the screens and the camera to the same frame rate and every movie in the take has one rate, so the editor never has to drop or repeat frames.

## Audio sync

Every mic has its own clock, and they drift apart: one hour can be a quarter of a second off. Snatch Cam corrects each mic onto the Mac's clock while it records, so a long take stays in sync to the end.

System audio is timed to when you heard it from your speakers, so a sound effect lines up with your reaction to it.

## Clips from other cameras

Clips [imported](importing.md) from another camera keep their own timecode, if they have any. Snatch Cam lines them up in its own player, and writes each clip's offset from the take's start into `take.json`. In your editor, sync them by sound: in Resolve, select a take's mic WAV and the clip, right-click, and choose **Auto Sync Audio › Based on Waveform**.

## Screen recordings from before 0.3.3

Before version 0.3.3, screen recordings came out a little washed out: greys were lighter than on the screen. Newer recordings match the screen. To fix an older one, set its input gamma to Rec. 709, gamma 2.4. If you corrected for this in your editor, leave that correction off new recordings.

## Crops and zooms from screen activity

Each take of a screen also saves where the focused window was, and where you clicked, dragged and scrolled, in pixels of the movie. That is what you need to crop to a window or zoom in on a click. Editors don't read it themselves: an AI agent can, or a script of your own. See [Screen activity](activity.md).

## Segments, markers and activity

Segments, markers and screen activity stay in Snatch Cam's own files (`segments.json`, `take.json`, `activity.jsonl` and `pointer.csv`). They are not added to the movies, and nothing is ever cut.
