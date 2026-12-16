<img src="assets/AppIcon.png" width="128" alt="Snatch Cam icon">

# Snatch Cam

A multi-source video recorder for macOS, for people who make videos and can't afford to lose a take.

[![Watch the 51-second walkthrough of Snatch Cam](assets/walkthrough.jpg)](https://snatch.camera/walkthrough.mp4)

- Record any number of displays, windows, areas of a screen, cameras, microphones and system audio at once. Each source goes to its own file, all on one clock, with a shared timecode.
- Files are playable at every moment, even after a crash or power cut.
- Projects and takes, with ratings, transcripts, titles and search by what was said.
- Saves what was on the screen with each take: focused window, clicks, scrolling and pointer, for an editor or an agent to crop and zoom by.
- Scriptable: the `snatch` CLI and an MCP server for agents.
- Built for editing in DaVinci Resolve.

**[Download it](https://snatch.camera/)**: it updates itself after that. Requires macOS 26 or later, on Apple silicon or Intel. Releases are signed and notarized by Apple; [what changed](CHANGELOG.md) in each.

**[Read the docs](https://snatch.camera/docs/)** (or [`docs/`](docs/) here) to learn how to use it: [getting started](https://snatch.camera/docs/getting-started.html), [sources](https://snatch.camera/docs/sources.html), [takes](https://snatch.camera/docs/takes.html), [screen activity](https://snatch.camera/docs/activity.html), [transcripts](https://snatch.camera/docs/transcripts.html), [importing footage](https://snatch.camera/docs/importing.html), [editing the files](https://snatch.camera/docs/editing.html), [the `snatch` command](https://snatch.camera/docs/cli.html), [agents (MCP)](https://snatch.camera/docs/agents.html) and [troubleshooting](https://snatch.camera/docs/troubleshooting.html).

The rest of this file is for working on Snatch Cam itself.

## Building

The repo has the engine (`SnatchCore`), the `snatch` CLI and MCP server, and the SwiftUI app (`SnatchCam`).

```sh
scripts/build-app.sh            # → dist/Snatch Cam.app (release; signed with your Developer ID if you have one, else Apple Development, else ad hoc)
open "dist/Snatch Cam.app"        # opens the Permissions sheet the first time
```

The app bundle also holds the CLI, at `Snatch Cam.app/Contents/MacOS/snatch`. To build only the CLI:

```sh
swift build -c release          # use release for real recordings (debug uses ~2× the CPU)
.build/release/snatch permissions --request   # once; grants go to the terminal app running it
```

`"Snatch Cam.app/Contents/MacOS/SnatchCam" --snapshot out.png [--takes | --settings] [--record N]` renders the real window, with live previews, to a PNG. Use it for headless UI checks.

## Reliability

| What | How |
|---|---|
| One clock | Everything is timestamped on the host clock. t0 is set 0.5 s in the future, after every source is delivering, so every file starts at exactly 0. |
| Audio drift | Each audio device is resampled onto the host clock (`DriftCorrector`). The Volt 1 runs at −68 ppm, which would otherwise slip ~245 ms per hour. |
| Constant frame rate | Screen frames are paced onto exact 1/fps slots. When the screen is idle, the last frame is repeated. |
| Crash safety | Movies are fragmented every 2 s and WAV headers are patched every second. `snatch recover` (automatic in the app and in MCP, in the background) finishes interrupted takes; one it cannot finish stays interrupted, says why, and is retried. |
| Frame rate match | If the camera runs at 29.97 or 59.94, the screen is paced at the same NTSC rate, and timecode tracks carry the matching frame duration. One rate per take means Resolve never drops or repeats frames. |
| Sleep | While recording, the Mac and its displays are kept awake. Sleeping displays are woken before a take, because a sleeping display disappears from the display list. A forced sleep (lid closed, Apple menu › Sleep) during a take is marked in it, in the app and `snatch record` alike: the files have a cut there. |
| System audio timing | Tap timestamps are shifted by the output device's latency (28 ms on MacBook speakers), so SYSTEM.wav lines up with when sound is heard. Measured mic vs. system: 0.3 ms. |
| Health | `snatch record` shows each source's fps, encoder backlog, peaks and disk time left, with warnings. They are saved into the take's `problems`. |

## Dev tools

- `snatch selftest-drift [--clicks] [--ppm -68] [--jitter-ms 0.3] [--no-dropout]`: runs the resampler against a simulated drifting device; prints PASS or FAIL and exits 1 outside its limits.
- `snatch tap-probe`: counts system-audio callbacks per 250 ms.
- `scripts/verify-take.sh DIR`: checks per-file duration, frames, gaps and timecode.
- `scripts/crash-test.sh DIR SECS -- …`: runs a take and `kill -9`s it after SECS seconds, then verifies it.
- `scripts/unique-frames.sh FILE`: counts frames whose content actually changed (true content fps).
- `scripts/make-avsync.sh OUT.mov`: writes a 20 s test video with a white flash and a beep at every whole second.
- `scripts/avsync-test.sh DIR OUT.mov -- …`: records while that video plays and has `scripts/av-sync.py` measure how
  far each recorded beep lands from its flash. `scripts/frame-counter.html` is a page that shows a running frame
  number, to record and count.

The scripts use the release build of `snatch` if there is one, else the debug build. They need `ffmpeg` (with
libx264), `ffprobe` and `ffplay`, plus `python3` with `numpy` for `av-sync.py`. `crash-test.sh` and `avsync-test.sh`
reuse DIR: they delete it first, but only if it holds a `take.json` and nothing but a take's files.
- `SNATCH_HOME=/tmp/x snatch …`: uses a throwaway library. API keys still come from the login Keychain, read-only: such a run cannot replace or remove a saved key (set the provider's environment variable to use another).

## Statistics and error reporting (Sentry)

The app reports usage statistics, crashes, app hangs, and every error shown in the bottom message bar (`Sources/SnatchCam/Telemetry.swift`). Where they go depends on the build:
- **With a DSN:** put your Sentry project's DSN in a `.sentry-dsn` file (git-ignored; `#` comment lines are fine) or in `SNATCH_SENTRY_DSN` before running `scripts/build-app.sh`. The DSN is written into the app's Info.plist, the script prints where it came from, and the app reports there. A plain `SENTRY_DSN` is ignored at build time, since it may belong to another project.
- **Without one:** the app reports only to Sentry Local on this Mac (`sentry local serve --open`, localhost:8969), and nothing leaves the machine.

```
open "dist/Snatch Cam.app" --args --sentry-test   # send a test error
```

Before anything is sent, home-folder paths, volume and device names, the user and computer name and anything key-shaped are removed from the text; errors that are the app working as intended (a project name already taken, a missing key or permission) are not reported; network breadcrumbs are off. A report says whether the Mac slept or woke shortly before the error. **Settings › Privacy › Send crash and error reports** switches them off.

**Usage statistics** (`Sources/SnatchCore/Usage.swift`) have their own switch there, and on the sheet shown at first launch; none are sent before that sheet is closed. They are Sentry metrics: `app.installed`, `app.updated`, `app.opened`, `take.*`, `transcription.*`, `import.finished`, `agent.call`, `feature.used` and `update.*`, plus Sentry sessions. An attribute can only be a number, a yes/no, or a word written in the source, so a project, device or file name cannot get in. Add an event with `library.usage.count("thing.happened")`, and keep [the privacy page](site/privacy.html) true. The `snatch` CLI sends nothing. Filter on `environment:production` to see real users: runs with `SNATCH_HOME` and source builds are `development`.

`SENTRY_DSN` in the environment overrides the built-in DSN (an empty value counts as not set); `SENTRY_SPOTLIGHT` is honoured only for a localhost URL; `SENTRY_DEBUG=1` shows SDK logs. The message bar's copy button copies the error with the app and macOS versions.

## Releases

1. Raise `VERSION`, and add its notes to the top of `CHANGELOG.md` (`## 0.3.1 — 2026-12-20`). Merge to `main` and let CI pass.
2. Run `scripts/release.sh`. It runs the tests, builds for Apple silicon and Intel, signs, notarizes, makes the DMG and the signed update feed, tags, and publishes the GitHub release. Installed copies offer the update within a day. It also updates [snatch.camera](https://snatch.camera/).

`scripts/release.sh --dry-run` does the build and packing and publishes nothing. What a Mac needs before its first release is listed at the top of the script. The website is described [below](#the-website-and-docs).

## The website and docs

[snatch.camera](https://snatch.camera/) is `site/` (plain HTML and CSS), `docs/` and `CHANGELOG.md`, built into `dist/site` by `scripts/build-site.py` and put on Cloudflare by `scripts/deploy-site.sh` (run that after changing any of them; `scripts/release.sh` runs it too). The build needs only Python: no packages.

The docs are the Markdown files in [`docs/`](docs/), which also read well here on GitHub. `build-site.py` turns each into a page with the site's header and footer, the list of pages beside it and a link to the next. `scripts/md.py` does the converting (the changelog uses it too). It handles the Markdown the docs use: headings, paragraphs, lists, `>` notes, code blocks, tables, and inline `code`, **bold**, *italic*, links and `<kbd>`. Link to another page as `cli.md` and to the rest of the site as `https://snatch.camera/…`: those work on GitHub and on the site alike.

`DOCS` in `build-site.py` sets the order of the pages and their names in the menu. To add a page, write `docs/NAME.md`, starting with its `#` heading and a one-paragraph introduction, then add it to `DOCS` and link it from `docs/index.md`. The build stops if a page is missing from either. To preview, run `python3 scripts/build-site.py --no-release` and serve `dist/site` (for example `python3 -m http.server -d dist/site`).

The docs are where how to use the app is written down: when a change does something people will notice, change the page that describes it in the same pull request. The app's Help menu opens https://snatch.camera/docs/.

## License

MIT, see [LICENSE](LICENSE).
