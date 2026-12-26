"""Scores the Windows code end to end on this Mac with the Mac app's three spoken meetings: transcribe, write, then look for the facts that must be there.
Usage: python3 scripts/eval.py [claude|ollama] (needs ../app/build/eval from the Mac app's eval/run.py, and a speech model: notewake --get-model parakeet-v3)"""
import json, pathlib, subprocess, sys
root = pathlib.Path(__file__).resolve().parent.parent; mac = root.parent / "app"; writer = sys.argv[1] if len(sys.argv) > 1 else "claude"; total = [0, 0]
hit = lambda alts, text: any(a in text for a in alts.split("|"))
out_dir = root / "target/eval"; out_dir.mkdir(parents=True, exist_ok=True)
for m in json.load(open(mac / "eval/meetings.json")):
    d = mac / "build/eval" / m["id"]
    out = subprocess.run([root / "target/debug/notewake", "--rehearse", d / "you.wav", d / "them.wav", d / "notes.txt", writer, m["shape"], m.get("names", "")], capture_output=True, text=True, timeout=1500).stdout
    (out_dir / f'{m["id"]}-{writer}.txt').write_text(out)
    if "\nNOTES\n" not in out: print(m["id"], "FAILED", out[-300:]); total[1] += len(m["facts"]) + len(m["tasks"]); continue
    script = out.split("TRANSCRIPT\n")[1].split("\nNOTES\n")[0].lower(); notes = out.split("\nNOTES\n")[1].split("\nASK\n")[0]; low = notes.lower()
    todo = low.split("## to do")[1] if "## to do" in low else ""
    missF = [f for f in m["facts"] if not all(hit(p, low) for p in f)]; heard = [f for f in missF if all(hit(p, script) for p in f)]
    missT = [t for t in m["tasks"] if not all(hit(p, todo) for p in t)]; bad = [w for w in m["wrong"] if w in low]
    kept = all(x.split(" ", 1)[1] in notes for x in m["notes"]); k = len(m["facts"]) + len(m["tasks"]); g = k - len(missF) - len(missT); total[0] += g; total[1] += k
    print(f'{m["id"]:9} {g}/{k}  tasks {len(m["tasks"]) - len(missT)}/{len(m["tasks"])} of {todo.count("- [")} listed  typed kept: {kept}  wrong: {bad}  missed: {missF + missT}  (heard but left out: {len(heard)})')
print(f"TOTAL {writer}: {total[0]}/{total[1]}")
