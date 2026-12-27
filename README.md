# Notewake

For Mac and Windows. Type a few words in a meeting. Notewake transcribes the rest on your computer and finishes your notes afterwards. No bot joins the call, and audio is never saved.

A free, open-source alternative to Granola. Not affiliated with Granola.

![Finished notes](docs/finished.png)

## What it does
- **Live transcript** of your microphone and the computer's sound, in separate You and Them lanes, using a speech model that runs on your computer.
- **Finished notes.** Your typed lines stay word for word, in black. Details in grey are added around them, each linked to the moment it was said.
- **Timeline ribbon** with a marker wherever you typed something. Click to jump there.
- **Ask** about one meeting or all of them, with times.
- **Choose the writer:** a model on your own computer (Apple's on Mac, Ollama on Windows), your own Claude Code or Codex sign-in, or publik.
- **Chat** across every meeting, a folder, a person or a company. It remembers the conversation.
- **Recipes:** saved questions you run by typing `/`. 16 built in (follow-up email, weekly recap, action items, coach me), and you can write your own.
- **People and companies,** with every meeting you had with them and what is still open.
- **Before you walk in:** a short brief from your earlier meetings with the same people.
- **Follow-up emails** that open in your mail app, ready to send.
- **About me:** a page about your role, projects and people that Claude and Codex can read.
- **18 note templates,** or your own.
- Offers to take notes when a call starts. Sends notes to Slack, Zapier or any webhook when you ask.
- Folders, search, calendar (Mac), import a recording, paste a transcript, Markdown and spreadsheet export.

![Chat](docs/chat.png)
![Before you walk in](docs/brief.png)

## Install on Windows (test build)
Needs Windows 10 or 11, 64-bit. Download `Notewake-1.1.0-windows-x64-setup.exe` from the [Windows test release](https://github.com/VedSoni-dev/notewake/releases/tag/windows-test-2). It is not signed, so Windows warns first: More info, Run anyway. **It has not been run on a real Windows PC yet**, so please [report what breaks](https://github.com/VedSoni-dev/notewake/issues). Source and details: [windows/](windows/).

## Install on Mac
Needs macOS 26 or later on Apple silicon. Writing on this Mac also needs Apple Intelligence turned on.

Download the app from [Releases](https://github.com/VedSoni-dev/notewake/releases), move it to Applications and open it. The build is not notarized by Apple yet, so macOS blocks the first launch: open System Settings, Privacy & Security, and press **Open Anyway**. It opens with Sign in with publik, so the first launch needs the internet.

macOS asks for the microphone and for System Audio Recording. Tell people when you are transcribing them; some places require everyone to agree.

## Claude and Codex
Settings has a Connect button for each, or run:
```sh
claude mcp add --scope user notewake -- /Applications/Notewake.app/Contents/MacOS/notewake-mcp
codex mcp add notewake -- /Applications/Notewake.app/Contents/MacOS/notewake-mcp
```
To read: `list_meetings`, `search_meetings`, `search_transcripts`, `get_meeting`, `list_tasks`, `list_people`, `list_folders`, `list_templates`, `get_about_me`.
To change things, when you ask: `save_finished_notes`, `update_meeting`, `create_meeting`, `save_about_me`.

## Where your words go
| Writer | Transcript text goes to |
|---|---|
| This Mac | Nowhere |
| Claude / Codex | Anthropic / OpenAI, through your own account |
| publik | publik |

Meetings are plain JSON files in `~/Library/Application Support/Notewake/meetings`. A webhook gets a note only when you press Send. The publik module sends sign-in and usage events, never meeting content.

## Build
```sh
swift test
scripts/build-app.sh                 # build/Notewake.app, ad-hoc signed
CONFIG=debug scripts/build-app.sh    # development build, no sign-in
```

## How good are the notes?
`python3 eval/run.py mac` speaks three short invented meetings, transcribes them and checks 33 facts and to-dos. With natural voices the on-device writer got 31 of 33 and Claude got 33 of 33, with no wrong dates. These are the meetings it was tuned on, so expect real calls to be harder.

## Limits
The Windows app is a test build and has no calendar. Not built: team sharing, phone apps, dictation into other apps, screenshots of shared screens, and direct CRM or Notion sync (use the webhook). Speech recognition mishears names and accents. The on-device writer is small, so check anything important against the linked line. Speakers are only You and Them.

MIT licensed.
