# Takes

Every time you record, you get a take: a folder with one file for each source. Takes is where you play them back, rate them and find what you said.

## Open Takes

Press <kbd>⌘T</kbd>, or click the film icon in the header. Takes opens at the bottom of the main window. To give it a window of its own, click **Open in its own window** in its header. **Dock at the bottom of the main window** puts it back. It also opens by itself after a project's first take.

Your takes are on the left, newest first, each with a picture from its movie, its length and its title. Click one, or press <kbd>↑</kbd> and <kbd>↓</kbd>, to switch. What was said in the open take is on the right, under **Transcript**.

The list shows every take in the project, newest first, with its title once it has one. A take with problems has an amber warning sign. Select it to read them.

## Play a take

- Select a take to play it. Click another angle to switch to it: playback stays at the same moment.
- Click **⊞** to play every angle at once. The one you select plays the sound.
- The strip of frames under the player shows the whole take. Click or drag on it to jump.
- The colored strip under that shows the take's [segments](transcripts.md#segments): green for a good attempt, amber for an earlier attempt or a flub, grey for chatter, and faint for no talking. Hover for its label, and click to jump there.
- The transcript is next to the player. Click the time above a paragraph to play from there.

## Keys

| Keys | What it does |
|---|---|
| <kbd>↑</kbd> <kbd>↓</kbd> | Previous or next take. |
| <kbd>G</kbd> <kbd>B</kbd> | Rate the selected take good or bad. Press again to clear it. |
| <kbd>J</kbd> <kbd>K</kbd> <kbd>L</kbd> | Play backwards, pause, play. Press <kbd>J</kbd> or <kbd>L</kbd> again to go faster, up to 8×. |
| <kbd>←</kbd> <kbd>→</kbd> | One frame back or forward. |
| <kbd>⇧←</kbd> <kbd>⇧→</kbd> | One second back or forward. |
| <kbd>[</kbd> <kbd>]</kbd> | Previous or next segment. |
| <kbd>⇧]</kbd> | Next good segment. |

## Rate takes

Rate a take with <kbd>G</kbd> or <kbd>B</kbd>, the **Good** and **Bad** buttons, or by right-clicking it. Then use the filters at the top of the list to show only good, bad or unrated takes.

Stopping a take with <kbd>⌥⌘B</kbd> rates it bad straight away.

A rating can have a note, such as “use this intro”. Notes are set from [the snatch command](cli.md) or by [an agent](agents.md): `snatch take rate 3 good --note "use this intro"`.

## Search what you said

Type in **Search what you said** at the top of the list and press <kbd>Return</kbd>. It finds the takes whose transcript or title has all the words. Put words in quotes to find an exact phrase, and end a word with `*` to find every word that starts with it.

## Markers

Press <kbd>⌥⌘M</kbd> while recording to mark a moment, such as a mistake to cut. The bottom of the window says **Marker at 2:14**. Markers are also in the menu bar's menu.

Markers are saved in the take's `take.json`, in seconds from the start. Takes doesn't show them, and they are not in the movie files. If the Mac sleeps during a take, Snatch Cam adds markers where it slept and woke.

## Delete a take

Right-click a take and choose **Move to Trash…**. All its files go to the macOS Trash, and you can put them back from there.

## What is in a take's folder

Each project folder has a `takes` folder, with one folder per take, such as `takes/007 2026-12-08 14.22.10`: the take's number, then the date and time it started. Right-click a take and choose **Show in Finder** to open it.

| File | What it is |
|---|---|
| `SCREEN.mov`, `SCREEN 2.mov`… | One for each display. |
| `AREA.mov`, `SAFARI.mov`… | One for each area, and one for each window, named after its app. |
| `TALKING HEAD.mov`, `CAMERA 2.mov`… | One for each camera. |
| `MIC.wav`, `MIC 2.wav`…, `SYSTEM.wav` | Each mic, and the system audio, as 48 kHz 24-bit WAV. |
| `take.json` | The take's details: its sources, start timecode, rating and note, markers, and any problems. |
| `transcript.txt`, `.srt`, `.json` | The [transcript](transcripts.md): plain text, subtitles, and every word with its time. |
| `summary.md` | The take's title. |
| `segments.json` | The attempts, flubs and chatter in the take. |
| `activity.jsonl`, `pointer.csv` | What was happening on the recorded screens: windows, clicks, scrolling and the pointer. See [Screen activity](activity.md). |
| `external/` | Clips [imported](importing.md) from other cameras. |

Window titles in `activity.jsonl` can be private: read [before you share a take](activity.md#before-you-share-a-take). Files you rename in the ⋯ settings of a source have your name instead. You can open, copy or edit any of these files: they are ordinary files. If you move take folders by hand, run `snatch rescan` so the list matches.
