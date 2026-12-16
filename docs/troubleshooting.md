# Troubleshooting

What to do when something doesn't record, or a take was cut off. Snatch Cam says what went wrong in the bar at the bottom of the window, and in Takes for a saved take.

## Permissions

When a permission is missing, an amber lock appears in the header. Click it, or choose File › Permissions…, to open the Permissions window. Each line says whether it is allowed.

- **Allow** asks macOS for it.
- **Open Settings** means you said no before. macOS won't ask again, so turn it on in System Settings › Privacy & Security yourself, then come back.
- Screen Recording only works after Snatch Cam is reopened. Click **Reopen** at the bottom of the window.

### Screen Recording is on, but it still doesn't work

This can happen if you used another copy of Snatch Cam before, such as one built from source. macOS shows it as allowed but still refuses it. To fix it:

1. Open System Settings › Privacy & Security › Screen & System Audio Recording.
1. Select Snatch Cam and click the **−** button to remove it.
1. Add it again with **+**, or just reopen Snatch Cam and allow it when asked.

### System audio is silent

System audio uses the same setting as screen recording: System Settings › Privacy & Security › Screen & System Audio Recording. Check that Snatch Cam is allowed there.

### The snatch command can't record

Permissions belong to the app that runs a program. When you run `snatch` in a terminal, that app is your terminal, so it needs the camera, microphone and screen recording permissions. Run `snatch permissions --request`. See [The snatch command](cli.md).

## A mic or camera sends nothing

### “Not heard yet: say something”

A mic says this until it hears something as loud as a voice. Speak, and watch its meter. If a take is 10 seconds in and a mic still hasn't heard anything, a red banner says so. Usually it is the wrong mic, it is muted, or its gain is turned down.

### When a device gives no sound or picture at all

Snatch Cam says why, when macOS tells it:

- **In use by another app:** another app has the camera or mic, and the message names it. Quit that app, or make it stop using the device, then try again.
- **Switched off (the lid or its privacy cover is closed):** a MacBook's own camera and mic stop when its lid is closed. Open the lid, or pick another device. Some cameras have a cover that does the same.
- **Disconnected:** plug it back in.
- **macOS gives no reason:** unplug it and plug it in again, or pick another device.

A virtual camera, such as one made by a streaming app, sends nothing until its app is open. Snatch Cam lists it with “*app* isn't running”.

During a take, a source that stops is reported in the bar at the bottom: for example “no picture from the camera for 5 s. Unplugged, asleep or taken by another app?”. The take keeps recording the other sources.

### A display or window is missing

A display that is unplugged says **Display not connected**, and a window whose app is closed says **Window not open**. Plug the display in or open the app, and Snatch Cam picks it up again. A minimised window can't be recorded: bring it back first.

### The previews are off

If Snatch Cam couldn't open the devices, the bar above the previews says why, with a **Retry** button. If you turned monitoring off with the eye in the header, the previews stay off until you record or turn it back on (<kbd>⌘\</kbd>).

## A take was cut off

Snatch Cam saves its files every two seconds as it records. If the app crashes, or the Mac loses power, the take is safe up to at most the last two seconds.

The next time Snatch Cam opens, it finishes those takes. The bottom bar says **Recovered 1 interrupted take**, and Takes marks it with a bandage icon. A take that can't be finished yet, for example because its drive isn't connected, stays interrupted, says why, and is tried again next time. You can also run `snatch recover`.

### The Mac went to sleep during a take

While recording, Snatch Cam keeps the Mac and its displays awake. Closing the lid, or choosing Apple menu › Sleep, still puts it to sleep. The take then has a gap: Snatch Cam adds markers where the Mac slept and woke, and lists the problem with the take.

### A transcript is missing

- If the app quit during a transcription, the take says it was interrupted. Click **Retry**.
- If it failed, the take says why. For an online service, check its key with **Test** in Settings. Then right-click the take and choose **Transcribe**.
- **No speech detected** means the mic heard nobody talking. Check the take's `MIC.wav`.

## The recording stutters

The Mac's video encoder can only do so much at once. Watch the **cpu** number at the bottom of the window: if it is near or over 100%, record a display at 2560 instead of 3840, or at 30 fps instead of 60. See [Sources](sources.md).

## ⌥⌘R does nothing

Another app may already use that shortcut. Snatch Cam says so when it opens. Use the Record button, or quit the other app and reopen Snatch Cam.

## Still stuck?

[Report the problem on GitHub](https://github.com/wesbos/snatch-cam/issues). The copy button in the bottom bar copies the error, with the versions of Snatch Cam and macOS, ready to paste.
