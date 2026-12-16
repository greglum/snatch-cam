# Screen activity

While a display, window or area is recorded, Snatch Cam also saves what was happening on it: which window was in front and where, clicks, drags, scrolling and the pointer. An editor, or an AI agent editing for you, can use it to crop, zoom and cut without studying the video frame by frame. It never records what you type.

## What is saved

- **The focused window,** and where it was in the picture.
- **The other visible windows,** front to back, and how much of each was covered.
- **Window titles,** such as the name of a document or a web page, unless you [leave them out](#turn-it-off-or-leave-out-titles).
- **Clicks,** with the app under the pointer. Right clicks are marked.
- **Drags,** from where to where, and **scrolling,** with when each started and stopped.
- **The pointer's position,** up to 60 times a second.

Every position is in pixels of the movie, measured from its top left. So a window's position can be used as a crop as it is, with no converting. Times are seconds from the start of the take, like the movies.

Only what a recorded movie shows is saved. A window that is off the recorded screens is left out. When you record a single window, only that window is in its movie. If the Mac is locked during the take, that is noted instead of the windows.

### What is not saved

- What you type.
- What is inside a window: the video has that.
- Notifications, menus, the Dock and the menu bar.
- Which way a scroll went: only that something scrolled, where, and for how long.

Takes recorded with only cameras and mics have no screen activity, and neither do takes from before version 0.3.7.

## Where it is

Two files in the take's folder, next to the movies:

- `activity.jsonl`: the first line lists the screen movies and their sizes. Every line after that is one event: the windows changed, a title changed, a click, a drag, or scrolling.
- `pointer.csv`: one row each time the pointer moves or a button changes. The columns are the time, the buttons held down (1 for the left, 2 for the right, 3 for both), then the x and y in each screen movie. They are empty when the pointer is outside that movie.

Both are written as the take records, so a take that is [cut off](troubleshooting.md#a-take-was-cut-off) keeps what was saved up to then. If they could not be written, the take lists that as a problem.

## Turn it off, or leave out titles

Screen activity is on by default, window titles included. To change that:

- **In the app:** open Settings (<kbd>⌘,</kbd>). Under **Screen activity**, switch off **Save windows, clicks and pointer with each take**, or switch off **Include window titles** to keep the rest.
- **From the command line:** `snatch config activity off`, `snatch config activity no-titles`, or `snatch config activity on`. The app and the command share this setting.
- **For one take:** `snatch record --no-activity`.

The setting applies to takes you record after changing it. Takes you already recorded keep their files.

## Before you share a take

The files stay in the take's folder. Snatch Cam never sends them anywhere, and they are not in the [usage statistics or error reports](https://snatch.camera/privacy.html#screen-activity). An agent you connect can read them, like the rest of the take.

Window titles can be private: the subject of an email, the name of a document, a website. Before you send a take's folder to someone, look at what is in it. To share a take without its titles, leave out `activity.jsonl`. Titles are only in that file, not in `pointer.csv`.

## Read it

The files are long. `snatch activity` turns a part of a take into short lines, one per change, with positions in pixels of the movie:

```sh
# All of take 7
snatch activity 7
# From 0:40 to 1:10 (seconds work too), with what was said in between
snatch activity 7 --from 0:40 --to 1:10 --transcript
# Positions in another screen movie
snatch activity 7 --movie "SCREEN 2"
# Any take's folder
snatch activity "/path/to/a take folder"
```

A line looks like this:

```
0:42.1–1:10.4  focus Code "server.ts" [0, 80, 1920, 2400] | also Slack [1900, 200, 1200, 1800] 40% covered
```

That says: from 0:42.1 to 1:10.4, the window in front was Code, showing `server.ts`, at x 0, y 80, 1920 wide and 2400 tall. Slack was visible too, partly covered. A long part is cut off after 300 lines: ask for a shorter range.

## For agents

Agents connected over [MCP](agents.md) read the same lines with the `get_activity` tool. It takes a take, and optionally `from`, `to`, `movie` and `transcript`.

To teach an agent what the data means and how to edit with it, run:

```sh
snatch skill install
```

That installs a skill for Claude Code in `~/.claude/skills`. Give another folder to install it somewhere else, or run `snatch skill` to print it.

Then ask, for example: “In take 7, zoom in on the window I clicked in when I said ‘config file’.”

## In your editor

Screen activity is not part of the movies. Your editor ignores it unless something reads it, such as an agent or a script of your own. See [Editing the files](editing.md).
