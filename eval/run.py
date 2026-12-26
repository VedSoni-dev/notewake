"""Scores Notewake end to end: speaks each invented meeting, transcribes it, writes notes, then checks the facts that must be there.
Usage: python3 eval/run.py [mac|claude] [runs]"""
import json, os, re, subprocess, sys, wave, pathlib
root = pathlib.Path(__file__).resolve().parent.parent; writer = sys.argv[1] if len(sys.argv) > 1 else "mac"; runs = int(sys.argv[2]) if len(sys.argv) > 2 else 1
app = root / "build/Notewake.app/Contents/MacOS/Notewake"; R = 24000; total = [0, 0]
def speak(who, text, out):
    """Natural voices when VOICE_CLI is set (a command taking: say TEXT -v VOICE -o FILE), otherwise the Mac's own."""
    cli = os.environ.get("VOICE_CLI")
    if cli: subprocess.run([cli, "say", text, "-v", "adrian" if who == "you" else "delia", "--format", "wav", "--sample-rate", str(R), "-o", out], check=True, stdout=subprocess.DEVNULL)
    else: subprocess.run(["say", "-v", "Reed (English (US))" if who == "you" else "Flo (English (US))", "-o", out, f"--data-format=LEI16@{R}", text], check=True)
def say(m, d):
    tracks = {"you": bytearray(), "them": bytearray()}
    for who, text in m["talk"]:
        speak(who, text, d / "p.wav")
        w = wave.open(str(d / "p.wav")); pcm = w.readframes(w.getnframes()) + b"\0\0" * (R // 2)
        for k in tracks: tracks[k] += pcm if k == who else b"\0" * len(pcm)
    for k, v in tracks.items():
        w = wave.open(str(d / f"{k}.wav"), "w"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes(bytes(v)); w.close()
def hit(alts, text): return any(a in text for a in alts.split("|"))
for m in json.load(open(root / "eval/meetings.json")):
    d = root / "build/eval" / m["id"]; d.mkdir(parents=True, exist_ok=True)
    if not (d / "you.wav").exists(): say(m, d)
    (d / "notes.txt").write_text("\n".join(m["notes"]) + "\n")
    for n in range(runs):
        out = subprocess.run([app, "-writer", writer, "-shape", m["shape"], "-names", m.get("names", ""), "--rehearse", d / "you.wav", d / "them.wav", d / "notes.txt", d], capture_output=True, text=True, timeout=400, env={**os.environ, "NOTEWAKE_HOME": str(root / "build/eval-home")}).stdout
        (d / f"{writer}-{n}.txt").write_text(out)
        if "\nNOTES\n" not in out: print(m["id"], "FAILED", out[-300:]); total[1] += len(m["facts"]) + len(m["tasks"]); continue
        script = out.split("TRANSCRIPT\n")[1].split("\nNOTES\n")[0].lower(); notes = out.split("\nNOTES\n")[1].split("\nASK\n")[0]; low = notes.lower()
        todo = low.split("## to do")[1] if "## to do" in low else ""
        missF = [f for f in m["facts"] if not all(hit(p, low) for p in f)]; heard = [f for f in missF if all(hit(p, script) for p in f)]
        missT = [t for t in m["tasks"] if not all(hit(p, todo) for p in t)]; bad = [w for w in m["wrong"] if w in low]
        kept = all(x.split(" ", 1)[1] in notes for x in m["notes"]); k = len(m["facts"]) + len(m["tasks"]); g = k - len(missF) - len(missT); total[0] += g; total[1] += k
        print(f'{m["id"]:9} {g}/{k}  tasks {len(m["tasks"]) - len(missT)}/{len(m["tasks"])} of {todo.count("- [")} listed  typed kept: {kept}  wrong: {bad}  missed: {missF + missT}  (heard but left out: {len(heard)})')
print(f"TOTAL {writer}: {total[0]}/{total[1]} = {100 * total[0] / max(1, total[1]):.0f}%")
