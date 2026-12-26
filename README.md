# Notewake for Windows

Type a few words in a meeting. Notewake transcribes the rest on your PC and finishes your notes afterwards. No bot joins the call, and audio is never saved. The Mac app is at https://github.com/VedSoni-dev/notewake.

![Finished notes beside the answers](docs/finished.png)

**Not released yet.** It has not run on a real Windows PC. See [TESTING.md](TESTING.md).

## How it is built
- `kit/`: the Mac app's NotewakeKit in Rust: notes format, spoken promises, moved dates, search, meeting files, writers, and `notewake-mcp.exe` with the same five tools.
- `app/`: the window (Tauri 2, plain HTML and JavaScript), the recorder (cpal: microphone and WASAPI loopback) and speech (sherpa-onnx).
- Target `x86_64-pc-windows-gnu`: mingw-w64 links everything on a Mac, with no Windows SDK to download. sherpa-onnx ships as prebuilt DLLs that need no Visual C++ runtime, and the same version runs on a Mac, so recognition is tested there.

```sh
cargo test -p notewake-kit     # shared rules
scripts/dev-mac.sh             # the window on a Mac, no sign-in (needs vendor/mac from sherpa-onnx 1.13.8)
python3 scripts/eval.py claude # three spoken meetings, 33 facts
scripts/build-windows.sh       # dist/: zip and installer
```

## Where things are on the PC
| What | Where |
|---|---|
| Meetings, one JSON file each, same format as the Mac app | `%APPDATA%\Notewake\meetings` |
| Speech models, crash note | `%LOCALAPPDATA%\com.vedsoni.notewake` |
| publik sign-in | `%LOCALAPPDATA%\publik` |

## Where your words go
| Writer | Transcript text goes to |
|---|---|
| This PC (Ollama) | Nowhere |
| Claude / Codex | Anthropic / OpenAI, through your own account |
| publik | publik |

Nothing is sent until you pick a writer. Speech models come from Hugging Face and GitHub at pinned versions with checked SHA-256 sums.

## Different from the Mac app
No calendar. The local writer is Ollama instead of Apple's model. Listed names correct the transcript when they are one letter off, instead of steering the recogniser. Spoken "I will" promises are added to the to-dos for every writer, not only the local one.

MIT licensed. See [THIRD-PARTY.md](THIRD-PARTY.md).
