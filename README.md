# Meeting Notes

A macOS menu-bar app that listens to your meetings, transcribes them on your Mac, pulls out
action items with headless Claude, and adds them to Apple Reminders.

## How it works

1. **Detects a meeting.** Polls Core Audio for meeting apps (Zoom, Meet in a browser, Teams,
   Slack, FaceTime, Webex) holding the microphone. Recording starts automatically and stops
   after 25 seconds of silence from those apps.
2. **Records two tracks.** System audio (everyone else) through ScreenCaptureKit and your
   microphone, as 16 kHz wav files, so the transcript can tell "You" from "Others".
3. **Transcribes on-device** with [WhisperKit](https://github.com/argmaxinc/WhisperKit). Audio
   never leaves the Mac.
4. **Extracts action items** by running `claude -p` (Claude Code, headless) on the transcript
   text. It uses your logged-in Claude subscription, no API key. Claude cannot take audio, which
   is why transcription happens locally first.
5. **Sets reminders** in an Apple Reminders list called "Meeting Actionables" for items that are
   yours (due date from the transcript, else 10:00 the next morning). They sync to your iPhone.

Meetings, transcripts and actionables are stored in
`~/Library/Application Support/MeetingNotes/`.

## Requirements

- macOS 15+, Xcode / Swift 6 toolchain
- [Claude Code](https://claude.com/claude-code) installed and logged in (`claude` on disk)

## Build and run

```sh
./bundle.sh        # builds build/MeetingNotes.app and installs ~/Applications/MeetingNotes.app
open ~/Applications/MeetingNotes.app
```

Grant Microphone, Reminders, Screen Recording and Notifications when asked. The build is
ad-hoc signed, so macOS asks again after a rebuild; set `SIGN_ID="<certificate name>"` to keep
permissions across rebuilds.

## Settings

Set with `defaults write com.mb.MeetingNotes <key> <value>`:

| key | default | meaning |
|---|---|---|
| `userName` | first word of your macOS name | how Claude refers to you |
| `claudeModel` | `sonnet` | model passed to `claude --model` |
| `claudePath` | auto-detected | path to the `claude` binary |
| `whisperModel` | WhisperKit's pick for your Mac | e.g. `openai_whisper-small` |
| `quietSeconds` | `25` | silence before a recording ends |

## Privacy

Only the transcript text is sent to Claude, through your own Claude Code login. The headless
call runs from an empty folder with hooks, MCP servers and tools disabled.

## License

MIT
