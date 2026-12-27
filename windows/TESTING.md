# Test on the Windows PC

Needs Windows 10 (1903 or later) or 11, x64, about 1 GB free. Use headphones for the main test. Note what fails and send `%LOCALAPPDATA%\com.vedsoni.notewake\crash.txt` if it exists. Write down the Windows version.

## 1. Install
- [ ] Run `Notewake-1.1.0-windows-x64-setup.exe`. It is not signed, so SmartScreen warns: More info, Run anyway. No administrator prompt should appear.
- [ ] It opens from the Start menu, with the right icon in the taskbar. On Windows 11 the title bar matches the sidebar.
- [ ] The zip also works: unpack it, run `Notewake.exe` from its folder. (It needs the WebView2 runtime. Windows 11 has it; the installer adds it on Windows 10.)

## 2. publik
- [ ] In PowerShell, in the zip's folder:
  `$env:PUBLIK_SELF_TEST=1; .\Notewake.exe | Out-String; Remove-Item Env:PUBLIK_SELF_TEST`
  prints `publik self-test: ok notewake 1.1.0`. The pipe matters: a windowed program prints nothing without it.
- [ ] Open the app. "Sign in with publik" opens a window inside the app, never the browser. After signing in, the app opens.
- [ ] No black console window flashes at any point, here or later.

## 3. Speech model
- [ ] Press New note, then Record. It asks first, showing sizes. Choose Parakeet (672 MB). Progress moves; Cancel, then Download again carries on where it stopped.

## 4. Both lanes
- [ ] In PowerShell: `.\Notewake.exe --live 30 | Out-Host`. Talk, and play a YouTube video of someone speaking. Lines come out as `You:` and `Them:`.
- [ ] In the app, record a real call for two minutes (Zoom, Meet or Teams). Your words are You, theirs are Them.
- [ ] Leave 30 seconds with nothing playing, then play speech again. Its times still match the clock next to the stop square.
- [ ] While recording, plug in or remove headphones. Both lanes carry on within a few seconds.
- [ ] Without headphones, the other side's words do not show up twice.
- [ ] Settings > Privacy & security > Microphone > turn off "Let desktop apps access your microphone", then record. Notewake says so and still records the PC's sound. Turn it back on.
- [ ] Task Manager: note CPU and memory while recording (expect 1 to 1.5 GB). The call stays smooth.
- [ ] Close the window while recording. It asks before stopping.

## 5. Notes
- [ ] Type three short lines during a recording, including one with a day in it. Say "I will send the report on Wednesday", then "Actually, Wednesday is a holiday, I will do Thursday".
- [ ] Click the stop square and pick a writer. Try Claude, and Codex, publik and Ollama if you have them. For Claude or Codex, note whether it was installed with npm or the installer.
- [ ] Your lines are there word for word in black, what was filled in is grey. The promise is a to-do, for Thursday. Clicking a time lights up the line where it was said.
- [ ] Ask "What do I owe people?" and one question of your own.
- [ ] Search, New folder (right-click a meeting), Save as Markdown, Import a recording, Delete (it lands in the Recycle Bin).
- [ ] Ctrl+N, Ctrl+R, Ctrl+Enter, Ctrl+F, Ctrl+O, Ctrl+comma. Ctrl+R must record, not reload.
- [ ] Dark mode, and 150% display scaling.
- [ ] Quit and reopen: everything is still there.

## 6. New in 1.1
- [ ] Open a meeting, press Add people, add `Ana <ana@northwind.com>`. Ana shows under People, Northwind under Companies.
- [ ] Type `/` in the question box, run Follow-up email, press Open in mail. Your mail app opens with the draft, addressed to Ana.
- [ ] Chat: run Weekly recap, then ask something about the answer.
- [ ] About me: write it from your meetings, change a line, reopen the app. The change is still there.
- [ ] New note, add the same person, press Prepare me.
- [ ] With Notewake open and not recording, join a call. Within a few seconds "In a call?" appears and the taskbar button flashes. No black window flashes.
- [ ] Import, Paste a transcript. Settings, Export everything as a spreadsheet, and open it in Excel.

## 7. MCP
- [ ] Settings, Connect next to Claude Code. In a new Claude session ask "list my Notewake meetings", then "rewrite the notes of the last one and save them". The open app shows them within two seconds.
- [ ] By hand: `'{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | & "$env:LOCALAPPDATA\Notewake\notewake-mcp.exe"` lists 13 tools.

## 8. Files
- [ ] `%APPDATA%\Notewake\meetings` holds JSON only. No audio file exists there or in `%TEMP%`.
- [ ] Copy one of these files to a Mac's `~/Library/Application Support/Notewake/meetings`. The Mac app opens it.
- [ ] Uninstall from Windows Settings. The meetings folder stays.
- [ ] If the Windows user name has an accent or non-Latin letters, note whether recording works.
