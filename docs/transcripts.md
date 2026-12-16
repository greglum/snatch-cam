# Transcripts and titles

After each take, Snatch Cam writes down what you said, gives the take a short title, and finds where each attempt at a line starts. That is what makes takes searchable.

## What happens after a take

1. The mic is transcribed, with the time of every word. If you record several mics, the first one (`MIC`) is used.
1. The transcript is given a title of three to seven words, which shows in the take list.
1. The transcript is split into [segments](#segments).

Takes are done one at a time, in the background. While you wait, Takes shows **Queued for transcription** or **Transcribing…**. A take stopped with <kbd>⌥⌘B</kbd> is skipped, so you don't pay to transcribe it. You can still transcribe it yourself.

The results are saved in the take's folder: `transcript.txt`, `transcript.srt` for subtitles, `transcript.json` with every word's time, `summary.md` with the title, and `segments.json`.

### Transcribe again

- Right-click a take and choose **Transcribe** or **Re-transcribe**.
- Above the take list, **Transcribe N takes without a transcript** does them all. After you add a key or switch services, **Re-transcribe N with …** redoes the takes that the old service transcribed.
- If the app quits during a transcription, the take says so, with a **Retry** button.

## Choose a service

With nothing set up, Apple's speech recognition transcribes on your Mac, and Apple Intelligence writes the titles. Nothing leaves your Mac, and you need no account. Titles need Apple Intelligence to be turned on.

To use an online service instead, open Settings (<kbd>⌘,</kbd>):

1. Click the service in the list, paste its API key, and click **Save**. **Get a key** opens the service's page for one. **Test** checks the key works.
1. Under Transcription, leave **Automatic**, or pick the service. Do the same under Titles.

**Automatic** uses a service you have saved a key for, or Apple if there is none. The menu shows which one it picked, such as **Automatic — OpenAI**. To be sure, pick the service yourself.

When you use an online service, the audio of each take is sent to it. See [Privacy](https://snatch.camera/privacy.html).

| Service | Transcripts | Titles | Notes |
|---|---|---|---|
| Apple (on-device) | ✓ | ✓ | No key. Titles need Apple Intelligence. |
| xAI (Grok) | ✓ | ✓ |  |
| OpenAI | ✓ | ✓ |  |
| Groq | ✓ | ✓ |  |
| Deepgram | ✓ |  |  |
| AssemblyAI | ✓ |  |  |
| ElevenLabs Scribe | ✓ |  |  |
| Google Cloud Speech | ✓ |  | The key's project needs the Cloud Speech-to-Text API turned on. |
| Anthropic (Claude) |  | ✓ |  |
| Custom | ✓ | ✓ | Any OpenAI-compatible server, such as Whisper on your own computer. Set its address in Settings. |

Each service's model can be changed in its row in Settings. Leave it empty for the default.

If a service is busy or the connection drops, Snatch Cam tries three more times before it gives up on a take.

### Language

Takes are transcribed in your Mac's language. To change that, pick another under **Language** in Settings, or **Detect automatically**. Apple and Google can't detect the language, so they keep using your Mac's.

### API keys

Keys are kept in your login Keychain, one for each service. The app and [the snatch command](cli.md) share them. An environment variable, such as `OPENAI_API_KEY` or `DEEPGRAM_API_KEY`, is used instead of the saved key when it is set.

### From the command line

```sh
# What is chosen, and which keys are set
snatch config
# Asks for the key; --clear removes it
snatch config key deepgram --stdin
# Pick the service for transcripts, and for titles (or auto)
snatch config transcription deepgram
snatch config summary anthropic
# Change a service's model; add --summary for its title model
snatch config model openai gpt-4o-transcribe
# The language spoken: a code, auto, or default for your Mac's
snatch config language fr
# The address of a custom, OpenAI-compatible server
snatch config custom-url http://localhost:8000/v1
# Take 7 again; --missing or --all for more
snatch transcribe 7
```

## Segments

A take often holds several tries at the same line: takes inside a take. After the title, the transcript is split into segments:

- **Good:** the last clean try at a line.
- **Earlier attempt:** false starts, flubs and tries that you said again later.
- **Chatter:** talk between tries, such as “let me do that again”.
- **No dialogue:** silences longer than a few seconds.

The service that writes titles finds them. Without one, Snatch Cam guesses from the pauses, from lines you started more than once, and from phrases like “one more time”.

Nothing is cut: segments only help you find your way. They show as a colored strip in [Takes](takes.md), where <kbd>[</kbd> and <kbd>]</kbd> jump between them and <kbd>⇧]</kbd> goes to the next good one. `snatch segments 7` lists them for take 7.
