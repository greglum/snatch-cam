# Sources

A source is anything Snatch Cam can record: a display, a window, an area of a screen, a camera, a mic, or the sound your Mac plays. Each one you choose is recorded to its own file, and all the files start at the same moment.

## Choose sources

Sources are listed on the left of the window, grouped by kind. Click the circle next to a source to record it. Click it again to stop recording it. Each project remembers its own choices.

Next to each screen and camera you record are the size and frame rate of its movie, with the settings it has now. Point at them for the codec and bitrate. What the display or camera itself can do is at the top of its settings (**⋯**).

You can record as many of each kind as you like: two displays, three cameras, two mics. Each gets its own file.

Hover a display, window or area in the list to see a red outline around it on your screen. The outline is never shown while recording, so it never ends up in a take.

### Hide sources you never use

Right-click a source and choose **Hide**. To get it back, click **+ N hidden** under its group, then **Show**. A source you are recording can't be hidden.

## Record a window or part of a screen

1. Click **+ Area or window**. Your screens dim.
1. To record one window, click it. To record an area, drag over it. Hold <kbd>⇧</kbd> while you drag to keep it 16:9. Press <kbd>Esc</kbd> to cancel.

The arrow next to the button lists the open windows by app, if you'd rather pick one by name.

**A window** is recorded by itself. You can move it, or cover it with other windows, and the recording still shows only that window. If you resize it during the take, it is scaled to fit. If its app quits and opens again, Snatch Cam finds the window again by its title. A window that is minimised can't be recorded, so bring it back before you start. Its rounded corners are black in the movie, unless you [make them transparent](#transparent-corners).

**An area** is a fixed part of one display. It records whatever is there. You can record several areas of one display, and the whole display as well.

To keep Snatch Cam's own windows out of display and area recordings (and their previews), turn on **Hide Snatch Cam from screen recordings** in **Settings › Recording** (<kbd>⌘,</kbd>). Single-window recordings are unaffected.

## Change a source's settings

Click **⋯** next to a source you are recording. What you can change depends on the kind:

- **Displays, windows and areas:** the file name, codec, bitrate, frame rate (30 or 60 fps), size (native, 3840 or 2560 wide) and bit depth.
- **Cameras:** the file name, codec and bitrate. A camera records at its largest size and its fastest frame rate, up to 60 fps.
- **Mics and system audio:** the file name, and which movies it goes in (below).

To reuse settings, choose **Save Current as Preset…** from the Preset menu in the same place.

Unless you change them, screens are recorded at 30 fps in HEVC, no wider than 3840 pixels, in 10-bit color (8-bit on Intel Macs). Cameras are HEVC at 45 Mb/s. Audio is 48 kHz, 24-bit.

### Transparent corners

To lay a window over something else in your editor, click **⋯** next to the window and set **Corners** to **Transparent**. Everything see-through in the window stays see-through, including the background of a translucent one.

The movie is then HEVC with alpha, in 8-bit color, so this isn't offered for H.264 or ProRes. Not every editor reads transparency in HEVC: try a short take in yours first. DaVinci Resolve does.

On an Intel Mac the movie is ProRes 4444 instead, because those Macs can't write HEVC with alpha fast enough. Editors read it well, but the files are big: up to about 150 GB an hour for 1920 × 1080 at 30 fps.

### The sharing icon

While a window is recorded, macOS covers its red, yellow and green buttons with a sharing icon, and the icon is in the movie too. To hide it, click **⋯** next to the window and set **Icon** to **Cover**. Snatch Cam then paints the three buttons back while it records. There is nothing to wait for afterwards.

It only changes that spot, and only while the icon is there. The painted buttons always look the same: they don't react to the pointer, and a pointer on top of them is hidden. What was under them can't be brought back later, so this is off unless you turn it on.

### File names

Files are named after what they record: `SCREEN.mov`, `SCREEN 2.mov`, `AREA.mov`, a window after its app (`SAFARI.mov`), `TALKING HEAD.mov` for the first camera, `CAMERA 2.mov`, `MIC.wav`, `MIC 2.wav` and `SYSTEM.wav`. Rename any of them in its **⋯** settings.

## Which audio goes in which movie

Every mic, and the system audio, is always recorded to its own WAV file. Each movie can also carry copies of the audio, in sync with its picture, so it plays and edits on its own.

By default every movie gets every audio source. To change that, look under a display or camera you are recording: there is a row of audio buttons. A lit button means that audio is in that movie. Click one to leave it out, or in. The **⋯** settings of a mic have the same choice as checkboxes.

Each preview says what audio its movie carries, such as **♪ MIC + SYSTEM**, or **no audio**.

## Previews and monitoring

The previews and meters are live before you record, so a take starts in under a second.

A camera preview can show guides: rule of thirds, centre, title safe, or a 16:9 or 9:16 frame with the outside dimmed. They are only in the preview, never in the file.

The eye in the header turns monitoring off (<kbd>⌘\</kbd>). Snatch Cam then closes every camera, mic and screen while you aren't recording, and the camera light goes out. Record still works: it opens the devices first, so the take starts a moment later, and closes them again afterwards. Snatch Cam remembers this setting. The eye on a single preview does the same for that one source.

### Mics that haven't heard you

A mic says **Not heard yet: say something** until it hears something as loud as a voice. After that, silence never sets off a warning. If a take is 10 seconds in and a mic still hasn't heard anything, a red banner says so. Check it is the right mic, and that it isn't muted.

## System audio

System audio is what your Mac plays: browser videos, app sounds, a call. It goes to `SYSTEM.wav`. It is timed to when you hear it, not when the app plays it, so it lines up with your mic.

## How much your Mac can record

Before you record, the bottom of the window shows how much space 10 minutes will take. Hover it to see each file, and how many hours fit on the disk. While recording, it shows the time left on the disk.

The **cpu** number at the bottom estimates how busy the Mac's video encoder will be. Near 100% it turns amber, and over 100% red: frames will queue up and motion will stutter. Record a display at 2560 instead of 3840, or at 30 fps instead of 60. A display you add when the encoder is already full starts at 2560 by itself.

ProRes isn't counted in that number. Its files are much bigger: a 3840 × 2160 screen at 30 fps is about 80 GB an hour in ProRes Proxy, the ProRes that the app offers for screens.
