# Agents (MCP)

AI agents such as Claude Code can run Snatch Cam: set up a scene, record a take, read the transcript and rate it. They connect over MCP, the Model Context Protocol.

## Connect an agent

The MCP server is the `snatch` command, which is inside the app. For Claude Code, run this once in a terminal:

```sh
claude mcp add snatch-cam -- "/Applications/Snatch Cam.app/Contents/MacOS/snatch" mcp
```

Other agents take the same command in their MCP settings: the program is `/Applications/Snatch Cam.app/Contents/MacOS/snatch` and its one argument is `mcp`. It talks over standard input and output.

## With the app open, or without it

When Snatch Cam is open, `snatch mcp` passes every request to the app. The agent and the window then share one recorder: a take the agent starts shows up in the window as it records, and it uses the app's camera, microphone and screen permissions. A plug icon with a green dot in the window's header shows that the server is on.

When the app is closed, `snatch mcp` runs a recorder of its own. Its permissions then belong to whatever started it, such as your terminal app. If they are missing, see [Troubleshooting](troubleshooting.md#permissions).

To make it always run its own recorder, use `snatch mcp --standalone`. Don't do that while the app is open: two recorders can't share a camera.

### Turn it off

Open Settings (<kbd>⌘,</kbd>) and switch off **Let agents control Snatch Cam (MCP server)**, under Agents. It is on by default. While it is on, programs running as you on this Mac can list your sources, see preview frames, and start and stop takes.

The app listens on 127.0.0.1 only, so other computers can't reach it. It writes the port and a token to `~/Library/Application Support/Snatch Cam/mcp-endpoint.json`, which only your user can read.

## The tools

Most tools take an optional `project`: a project's name, or the start of it. Without one they use the current project.

### Sources and projects

- `list_sources`: displays, cameras, mics, system audio and open windows, with the names to use in `update_scene`.
- `list_projects`, `create_project`, `switch_project`.
- `get_scene`: the project's sources and settings, and the size of 10 minutes of recording next to the free disk space.
- `update_scene`: choose displays, windows, areas, cameras and mics, their settings, and which audio goes in which movie. See [Sources](sources.md). Not while recording.

### Recording

- `start_recording`: starts a take. Set `max_seconds` so it stops by itself if the agent forgets.
- `stop_recording`: stops it and returns a report of each file, with any problems.
- `get_status`: whether a take is running, and its live health.
- `add_marker`: marks this moment of the running take, with an optional label.
- `get_preview_frame`: a picture of what a screen or camera sees now, to check the framing.

### Takes

- `list_takes`: takes with their rating, note and problems. Filter by `good`, `bad` or `unrated`.
- `get_take`: a take's files, sources, start timecode and health report.
- `rate_take`: good, bad or clear, with an optional note.
- `trash_take`: moves a take to the Trash. The agent has to pass `confirm: true`, and should only do it when you asked.

### Transcripts

- `transcribe_take`, `transcribe_takes`: run transcription and the title again, for one take or for several.
- `get_transcript`: the text, the title and the segments. With `words: true`, also the time of every word.
- `segment_take`: finds the attempts, flubs and chatter again.
- `get_activity`: what was on the screen during a part of a take: the focused window and where it was, the other windows, clicks, drags and scrolling, in pixels of the movie. Takes `from`, `to`, `movie` and `transcript`. See [Screen activity](activity.md).
- `search_transcripts`: searches what was said in every take.
- `get_transcription_settings`, `update_transcription_settings`: which service transcribes and titles, and with which model. API keys can only be set by you, in the app's Settings or with `snatch config`.

### Maintenance

- `rescan_project`: rebuilds the take list from the folders on disk, after you moved or copied some by hand.
- `recover_takes`: finishes takes cut off by a crash or power cut. This also happens by itself when the server starts.

## Teach it to edit

`snatch skill install` installs a skill that explains takes and screen activity to Claude Code, in `~/.claude/skills`. With it, an agent can find the window you were talking about and turn it into a crop or a zoom. See [Screen activity](activity.md#for-agents).

## Things to ask for

- “Record my main display and the camera for 30 seconds, then tell me if anything went wrong.”
- “Which of today's takes have a clean intro? Mark the best one good.”
- “Find the take where I said ‘grid template areas’.”
