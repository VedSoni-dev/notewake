# Notewake

Type a few words in a meeting. Notewake transcribes the rest on your Mac and finishes your notes afterwards. No bot joins the call, and audio is never saved.

A free, open-source alternative to Granola. Not affiliated with Granola.

![Finished notes beside the transcript](docs/finished.png)

## What it does
- **Live transcript** of your microphone and the Mac's sound, in separate You and Them lanes, using Apple's on-device speech model.
- **Finished notes.** Your typed lines stay word for word, marked in orange. Details are added around them, each linked to the moment it was said.
- **Timeline ribbon** with a marker wherever you typed something. Click to jump there.
- **Ask** about one meeting or all of them, with times.
- **Choose the writer:** this Mac, your own Claude Code or Codex sign-in, or publik.
- Templates, folders, search, calendar, import a recording, Markdown export.

## Install
Needs macOS 26 or later on Apple silicon. Writing on this Mac also needs Apple Intelligence turned on.

Download the app from [Releases](https://github.com/VedSoni-dev/notewake/releases), move it to Applications and open it. The build is not notarized by Apple yet, so macOS blocks the first launch: open System Settings, Privacy & Security, and press **Open Anyway**. It opens with Sign in with publik, so the first launch needs the internet.

macOS asks for the microphone and for System Audio Recording. Tell people when you are transcribing them; some places require everyone to agree.

## Claude and Codex
Settings has a Connect button for each, or run:
```sh
claude mcp add --scope user notewake -- /Applications/Notewake.app/Contents/MacOS/notewake-mcp
codex mcp add notewake -- /Applications/Notewake.app/Contents/MacOS/notewake-mcp
```
Tools: `list_meetings`, `search_meetings`, `get_meeting`, `list_tasks`, `save_finished_notes`.

## Where your words go
| Writer | Transcript text goes to |
|---|---|
| This Mac | Nowhere |
| Claude / Codex | Anthropic / OpenAI, through your own account |
| publik | publik |

Meetings are plain JSON files in `~/Library/Application Support/Notewake/meetings`. The publik module sends sign-in and usage events, never meeting content.

## Build
```sh
swift test
scripts/build-app.sh                 # build/Notewake.app, ad-hoc signed
CONFIG=debug scripts/build-app.sh    # development build, no sign-in
```

## How good are the notes?
`python3 eval/run.py mac` speaks three short invented meetings, transcribes them and checks 33 facts and to-dos. With natural voices the on-device writer got 31 of 33 and Claude got 33 of 33, with no wrong dates. These are the meetings it was tuned on, so expect real calls to be harder.

## Limits
macOS only for now. Speech recognition mishears names and accents. The on-device writer is small, so check anything important against the linked line. Speakers are only You and Them.

MIT licensed.
