# The snatch command

`snatch` does from a terminal most of what the app does: set up a scene, record, rate takes, transcribe and search. It works on the same projects and takes as the app.

## Set it up

The command comes with the app, at `/Applications/Snatch Cam.app/Contents/MacOS/snatch`. To type just `snatch`, add this line to `~/.zshrc` and open a new terminal window:

```sh
alias snatch='"/Applications/Snatch Cam.app/Contents/MacOS/snatch"'
```

macOS gives permissions to the app that runs a program, so `snatch record` needs your terminal app to be allowed to use the camera, microphone and screen. Ask for them once:

```sh
snatch permissions --request
```

Run `snatch permissions` later to see what is allowed. Screen recording needs the terminal app reopened after you allow it.

> Quit Snatch Cam before you run `snatch record`: two recorders can't share a camera. For scripts that run while the app is open, use [the MCP server](agents.md), which works through the app.

## Everyday use

```sh
# Make ~/Movies/Snatch Cam/Course Intro, and switch to it
snatch project new "Course Intro"

# See the names of your displays, cameras, mics and windows, then pick some
snatch sources
snatch scene set --display "Studio Display" --camera FaceTime --mic MacBook --system

# Record. Ctrl-C stops.
snatch record

# List takes (✓ good, ✗ bad, · unrated), rate one, and search what you said
snatch takes
snatch take rate 3 good --note "use this intro"
snatch search '"screen capture"'

# Switch projects by the start of the name
snatch project use course
```

A device name only needs enough of the name to pick one device.

After a take, `snatch record` transcribes it and writes a title, like the app. Add `--no-post` to skip that. While it records, one line shows each source's frame rate, the audio levels and the disk time left.

## Commands

### Projects and scenes

- `snatch project new NAME [--folder PATH]`: make a project and switch to it.
- `snatch project list`, `snatch project use NAME`, `snatch project show`.
- `snatch project open PATH`: add back a project folder that is already on disk, such as one copied from another Mac.
- `snatch scene`: the current project's sources and settings, with the estimated size of 10 minutes.
- `snatch scene set OPTIONS`: change them. The options are listed [below](#scene-options).

### Recording

- `snatch record [--seconds N] [--project NAME] [OPTIONS] [--no-post] [--no-activity] [--hide-self | --no-hide-self]`: record a take in the current project. Options given here change this take only.
- `snatch config hide-self on|off`: leave Snatch Cam's own windows out of display and area recordings (and previews).
- `snatch record --out DIR [--seconds N] OPTIONS`: record into a folder, outside any project. It is not transcribed. It refuses a folder that already holds a take, unless you add `--force`, which moves the old files to the Trash.
- `snatch preview screen|camera|NAME [--out FILE]`: save a JPEG of what a source sees now.

`snatch record` stops on Ctrl-C, when it is sent `kill`, or when the terminal closes. The take is finished properly in each case.

### Takes

- `snatch takes [--project NAME]`: list the takes.
- `snatch take show N`: one take's folder, timecode, problems and title.
- `snatch take rate N good|bad|clear [--note TEXT]`.
- `snatch take trash N`: move a take to the Trash. It asks first, unless you add `--yes`.
- `snatch search QUERY [--project NAME]`: takes that contain all the words. `"exact phrase"` and `prefix*` work. With `--raw`, the query is [SQLite FTS5](https://www.sqlite.org/fts5.html#full_text_query_syntax) syntax, such as `intro OR outro`.
- `snatch rescan`: rebuild the take list from the folders on disk.
- `snatch recover [DIR]`: finish takes that were cut off by a crash or power cut.

### Transcripts

- `snatch transcribe N`: transcribe take N again, and write its title. `--missing` does every take without a transcript, `--all` every take. `--provider ID` picks the service.
- `snatch segments N [--redo]`: the attempts, flubs and chatter in take N.
- `snatch config`, and the rest of the `config` commands, are on [Transcripts and titles](transcripts.md#choose-a-service).

### Screen activity

- `snatch activity N|FOLDER [--from T] [--to T] [--movie NAME] [--transcript]`: the windows, clicks and scrolling during take N, or in any take's folder, as short lines. `T` is seconds or a time like `1:30`. See [Screen activity](activity.md#read-it).
- `snatch config activity on|no-titles|off`: save screen activity with each take, without window titles, or not at all. `snatch record --no-activity` leaves it out of one take.
- `snatch skill`: prints instructions that teach an agent to use it. `snatch skill install [FOLDER]` installs them as a skill, by default in `~/.claude/skills`.

### Other

- `snatch import`: clips on a camera card. See [Importing footage](importing.md#from-the-command-line).
- `snatch mcp`: the MCP server for agents. See [Agents](agents.md).
- `snatch --help`: every command and option.

## Scene options

These work with `snatch scene set` and `snatch record`.

| Option | What it does |
|---|---|
| `--display NAME` | Record a display. Separate names with commas to record several. `none` records none. |
| `--camera NAME`, `--mic NAME` | The same for cameras and mics. |
| `--window APP-OR-TITLE` | Record one window, by its app or title. |
| `--area WxH+X+Y` | Record part of the main display, in pixels from its top left. `DISPLAY@WxH+X+Y` for another display. |
| `--system`, `--no-system` | Record the Mac's sound, or stop. |
| `--audio-in "VIDEO=AUDIO,AUDIO"` | Which audio goes in a movie. Repeat it for each movie. `"SCREEN="` makes a silent movie. |
| `--screen-fps 30` | Frame rate for displays, windows and areas. |
| `--screen-size WxH\|native\|auto`, `--screen-long-edge 2560` | Size of screen recordings. |
| `--screen-codec`, `--camera-codec` | `hevc`, `h264`, `proresProxy` or `proresLT`. |
| `--screen-mbps`, `--camera-mbps` | Bitrate in megabits a second. |
| `--screen-8bit`, `--screen-10bit` | Bit depth of screen recordings. |
| `--window-transparent`, `--no-window-transparent` | Keep a window's rounded corners [transparent](sources.md#transparent-corners), or black. |
| `--window-cover-icon`, `--no-window-cover-icon` | Paint a window's buttons [over the sharing icon](sources.md#the-sharing-icon), or leave it. |
| `--screen-name`, `--camera-name`, `--mic-name` | Rename the first display, camera or mic's file. |

## For scripts

- `--json` prints the result as JSON. `snatch record --status-json` prints one line of JSON a second while recording. With either, everything meant for people goes to standard error.
- The exit status is 0 when it worked, 1 when it failed, and 3 when it worked with something to report, such as a take saved with problems.
- A value for `--seconds` that isn't a number fails, rather than recording until the disk is full.
- Give each option once. An option given twice is refused, rather than one of them being ignored. Only `--audio-in` can be repeated.
