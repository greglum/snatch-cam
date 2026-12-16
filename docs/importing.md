# Importing footage

Shot a second angle on another camera while you recorded? Plug it in. Snatch Cam finds the clips that were filmed during your takes, copies them in, and lines them up by sound.

## Which cameras work

Any camera or memory card that shows up on your Mac as a drive with a `DCIM` folder: an Insta360, or the card from most other cameras. Snatch Cam reads `.mp4`, `.mov` and `.m4v` clips. An Insta360 card is named after its model. Other cameras are just called Camera.

Set the camera's clock to the right time. Snatch Cam uses it to find which take each clip belongs to, and copes with a clock that is up to two minutes off.

## Import clips

1. Open the project you recorded in.
1. Plug in the camera or its card. A banner names the camera and says how many clips match takes in this project.
1. Click **Review…**. The import window lists the clips.
1. Check the clips you want, and click **Import**.

Clips filmed during a take are listed first, already checked, with the take they match, such as **→ take 003**. Other clips are grouped by day, and are not checked. Clips you imported before say **Imported**.

To watch a clip first, select it and press <kbd>Space</kbd>.

### Shot types

Each clip is marked as a **talking head**, a **second angle** or **b-roll**. Snatch Cam guesses from the faces in a few frames. Change it in the import window if it guessed wrong. The type decides the folder the clip goes in.

## Where the clips go

- A clip filmed during a take goes into that take's folder, in `external/<camera>/<type>/`. It shows up as another angle in [Takes](takes.md), in sync with the rest.
- Other clips go into the project's folder, in `external/<camera>/<type>/`. They are transcribed in the background, so you can read what was said in them.

An Insta360's small preview file (`.lrv`) is copied with its clip.

## How clips are synced

A camera's clock is never exact, and even a second off is too much to edit with. So Snatch Cam starts from the clock, then compares the clip's sound with the take's mic, and moves the clip until they match to the sample.

If the sound doesn't match clearly, for example because the camera had no mic, it keeps the clock's timing. The take's `take.json` says which one was used for each clip: `audio` or `clock`.

## Your card is safe

Snatch Cam only reads the card. Nothing on it is renamed, marked or deleted, so you can import the same card again, or into another app. Each copy is checked against the original before it is kept. Snatch Cam remembers what you imported.

## From the command line

```sh
# List the newest 12 clips on each card; --all lists every one
snatch import
# Copy every clip that matches a take
snatch import --matched
# Copy clips by name
snatch import VID_0042.mp4
```
