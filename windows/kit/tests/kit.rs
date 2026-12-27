//! The Mac app's KitTests, case for case, then the cases that are new on Windows.
use notewake_kit::extras::*;
use notewake_kit::engines::{connect_args, connect_command, curl_line, find_in, Cancel, Tool};
use notewake_kit::lane::*;
use notewake_kit::promises::{self, dated, merge, missed, moved, vows, Promise};
use notewake_kit::store::Store;
use notewake_kit::writer::{chunk, owed, parse};
use notewake_kit::*;
use std::collections::BTreeMap;
use std::time::Duration;

struct Echo(&'static str);
impl Engine for Echo { fn name(&self) -> String { "Echo".into() } fn window(&self) -> usize { 9000 } fn reply(&self, _: &str, _: &str) -> Result<String, Fail> { Ok(self.0.into()) } }

fn line(at: f64, who: Speaker, text: &str) -> Line { Line::new(at, who, text) }
fn stamps(s: &[(&str, f64)]) -> BTreeMap<String, f64> { s.iter().map(|(k, v)| (k.to_string(), *v)).collect() }
fn sample() -> Meeting {
    Meeting { duration: 60.0, notes: "launch date?\n- pricing worries".into(), stamps: stamps(&[("launch date?", 3.0), ("pricing worries", 21.0)]),
        lines: vec![line(2.0, Speaker::Them, "We open the kiosk on March ninth."), line(20.0, Speaker::You, "The price still feels high."), line(40.0, Speaker::Them, "Priya will send the revised quote by Friday.")], ..Meeting::new("Kiosk launch") }
}
fn texts(b: &[Block]) -> Vec<&str> { b.iter().map(|b| b.text.as_str()).collect() }
fn read(raw: &str) -> Vec<Block> { parse(raw, &[], &BTreeMap::new(), 0.0, &[]) }
fn said(p: &[Promise]) -> Vec<String> { p.iter().map(|p| format!("{}: {}", p.owner, p.action)).collect() }
fn temp() -> Library { Library::new(Some(std::env::temp_dir().join(new_id()))) }

#[test] fn typed_notes_always_survive() {
    let m = sample();
    let b = parse("# Launch\n> Launch date\n- [0:02] Opens March ninth\n! [0:40] Priya: send revised quote by Friday\n- [9:59] made up time", &m.typed_lines(), &m.stamps, 60.0, &[]);
    assert_eq!(b.iter().filter(|b| b.mine).map(|b| b.text.as_str()).collect::<Vec<_>>(), ["launch date?", "pricing worries"]);
    assert!(b.last().unwrap().kind == Kind::Task && b.last().unwrap().at == Some(40.0));
    assert_eq!(b.iter().find(|b| b.text == "made up time").unwrap().at, None);
}
#[test] fn left_out_notes_land_by_their_moment() {
    let m = sample();
    let b = parse("# Launch\n- [0:02] Opens March ninth\n# Price\n- [0:20] Feels high\n! [Friday] Priya: send the revised quote", &m.typed_lines(), &m.stamps, 60.0, &m.lines);
    assert_eq!(texts(&b), ["Launch", "launch date?", "Opens March ninth", "Price", "pricing worries", "Feels high", "To do", "Priya: send the revised quote"]);
    assert_eq!(b.last().unwrap().at, Some(40.0));
}
#[test] fn repeats_collapse_but_numbers_stay() {
    assert_eq!(texts(&read("# Trial\n- Trial in 2 clinics\n- Trial in 2 clinics for 30 days\n- Trial in 5 clinics"))[1..], ["Trial in 2 clinics for 30 days", "Trial in 5 clinics"]);
}
#[test] fn missed_lines_are_the_specific_ones() {
    let t = "[0:01] Them: We spend about $40,000 a year on it\n[0:05] You: That sounds like quite a lot\n[0:09] Them: Ask our operations lead Marisol about that";
    assert_eq!(missed(t, "Marisol leads operations").len(), 1);
    assert!(dated("call on Thursday") && !dated("send the report"));
}
#[test] fn moved_days_follow_the_final_plan() {
    let later: Vec<String> = ["[1:06] Them: I will ask her tomorrow.", "[1:10] You: Actually, wait, Wednesday is a holiday for us.", "[1:13] You: Can we do Thursday at 10?"].map(String::from).to_vec();
    assert_eq!(moved("Join a call on Wednesday at 10", &later).as_deref(), Some("Join a call on Thursday at 10"));
    assert_eq!(moved("Set up both by Monday", &later), None);
}
#[test] fn spoken_promises_are_found() {
    let v = vows("[0:37] You: It stays here. I can send our security report tonight.\n[1:00] Them: I'll be honest, no.\n[1:02] Them: And I will tell support about the new date.\n[1:04] You: I will, will I?");
    assert_eq!(said(&v), ["You: send our security report tonight", "Them: tell support about the new date"]);
}
#[test] fn only_real_echoes_are_dropped() {
    let (them, order) = (line(52.0, Speaker::Them, "I will."), line(53.0, Speaker::Them, "I will order 200 tubes by Friday."));
    let you = line(58.0, Speaker::You, "Yes, I will send you the sign text tomorrow.");
    assert!(!them.echoes(&you) && !order.echoes(&you));
    assert!(order.echoes(&line(54.0, Speaker::You, "I will order 200 tubes Friday.")));
}
#[test] fn promises_keep_owner_and_deadline() {
    let t = "[0:52] Them: I will order 200 tubes by Friday.\n[0:57] You: Yes, I will send you the sign text tomorrow.";
    assert_eq!(said(&merge(vec![Promise::new("0:52", "I", "order 200 tubes")], vows(t), t)), ["Them: order 200 tubes by Friday", "You: send you the sign text tomorrow"]);
    assert_eq!(merge(vec![Promise::new("0:57", "I", "call Omar")], vec![], t)[0].owner, "You");
}
#[test] fn owed_comes_from_the_tasks() {
    let mut m = sample();
    m.blocks = vec![Block::new(Kind::Task, "You: send the sign text tomorrow", Some(57.0)), Block::new(Kind::Task, "Them: order tubes", None), Block { done: true, ..Block::new(Kind::Task, "You: old one", None) }];
    assert_eq!(owed("What do I owe people?", &[m.clone()]).as_deref(), Some("- Send the sign text tomorrow [0:57]"));
    assert_eq!(owed("What did we decide?", &[m]), None);
}
#[test] fn empty_and_repeated_headings() {
    let b = read("# A\n# B\n- one thing\n# C\n- two thing\n# b\n- three thing");
    assert_eq!(b.iter().filter(|b| b.kind == Kind::Heading).map(|b| b.text.as_str()).collect::<Vec<_>>(), ["C", "B"]);
    assert_eq!(b.len(), 5);
}
#[test] fn stamps_follow_edits() {
    let mut m = Meeting::default();
    for (t, s) in [("l", 4.0), ("launch", 6.0), ("launch\n", 8.0), ("launch\np", 12.0), ("launch\nprice", 15.0)] { m.edit_notes(t, Some(s)); }
    assert_eq!(m.stamps, stamps(&[("launch", 4.0), ("price", 12.0)]));
}
#[test] fn chunks_keep_every_line() {
    let t = (0..200).map(|i| format!("[0:{}] You: line {i}", i % 60)).collect::<Vec<_>>().join("\n");
    let c = chunk(&t, 500);
    assert!(c.len() > 5 && c.join("\n") == t);
}
#[test] fn empty_answer_is_an_error() {
    assert!(matches!(Writer::new(&Echo("Sorry, no.")).finish(&sample(), "Group by topic.", &|_| {}), Err(Fail::Message(_))));
}
#[test] fn clock_round_trip() {
    assert_eq!(clock(3725.0), "1:02:05");
    assert!(seconds("1:02:05") == Some(3725.0) && seconds("0:07") == Some(7.0) && seconds("x").is_none());
}
#[test] fn mcp_reads_searches_and_saves() {
    let (lib, m) = (temp(), sample()); lib.save(&m).unwrap();
    let s = mcp::McpServer { library: lib.clone() };
    let call = |n: &str, a: String| s.handle(&format!(r#"{{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{{"name":"{n}","arguments":{a}}}}}"#)).unwrap();
    assert_eq!(s.handle(r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#), None);
    assert!(s.handle(r#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#).unwrap().contains("2025-06-18"));
    assert!(call("search_meetings", r#"{"query":"revised quote"}"#.into()).contains("[0:40]"));
    assert!(call("get_meeting", r#"{"id":"../../etc/passwd"}"#.into()).contains(r#""isError":true"#));
    assert!(call("save_finished_notes", format!(r##"{{"id":"{}","notes":"# Launch\n- [0:02] Opens March ninth"}}"##, m.id)).contains("Saved"));
    assert_eq!(lib.load(&m.id).unwrap().blocks.iter().filter(|b| b.mine).count(), 2);
    let names: Vec<String> = mcp::tools().as_array().unwrap().iter().map(|t| t["name"].as_str().unwrap().into()).collect();
    assert_eq!(names, ["list_meetings", "search_meetings", "get_meeting", "list_tasks", "save_finished_notes", "search_transcripts", "list_people", "list_folders", "list_templates", "get_about_me", "save_about_me", "update_meeting", "create_meeting"]);
    assert!(s.handle("not json").unwrap().contains("-32700"));
    std::fs::remove_dir_all(lib.root).unwrap();
}

// New on Windows.

#[test] fn every_writer_keeps_spoken_promises() {
    let mut m = sample();
    m.lines.push(line(45.0, Speaker::You, "I will book the Wednesday call with Omar."));
    m.lines.push(line(48.0, Speaker::Them, "Actually, wait, Wednesday is a holiday. Can we do Thursday?"));
    m.lines.push(line(52.0, Speaker::You, "Sure. I'll send version 3.5 of the plan tonight. I will also tell Priya."));
    let b = Writer::new(&Echo("# Launch\n- [0:02] Opens March ninth\n! [0:40] Priya: send the revised quote by Friday\n! [0:52] You: send plan version 3.5 tonight")).finish(&m, "Group by topic.", &|_| {}).unwrap();
    let tasks: Vec<&str> = b.iter().filter(|b| b.kind == Kind::Task).map(|b| b.text.as_str()).collect();
    assert_eq!(tasks, ["Priya: send the revised quote by Friday", "You: send plan version 3.5 tonight", "You: book the Thursday call with Omar", "You: tell Priya"]);
    assert_eq!(b.iter().filter(|b| b.mine).count(), 2);
}
#[test] fn a_promise_already_written_is_not_repeated() {
    let t = "[0:52] Them: I will take care of that by Friday.";
    assert_eq!(promises::left_out("! [0:52] Them: order the tubes by Friday", t), "");
    assert_eq!(promises::left_out("", t), "! [0:52] Them: take care of that by Friday\n");
}
/// A file as Swift's JSONEncoder writes it: sorted keys, whole seconds, no empty optionals, capital ids.
#[test] fn mac_files_open_and_come_back_the_same() {
    let mac = r#"{"blocks":[{"at":40,"done":false,"id":"7B0C2B6E-6A0E-4D43-9C39-6F0E0B8E8C11","kind":"task","mine":false,"text":"Priya: send it"}],"created":"2026-12-25T23:46:12Z","duration":65.5,"id":"0E0A0D0C-6A0E-4D43-9C39-6F0E0B8E8C22","levels":[0,0.25],"lines":[{"id":"1B0C2B6E-6A0E-4D43-9C39-6F0E0B8E8C33","speaker":"them","start":2.5,"text":"Caf\u00e9 9\/10"}],"notes":"launch","stamps":{"launch":3},"title":"Kiosk","writtenBy":"Claude"}"#;
    let m: Meeting = serde_json::from_str(mac).unwrap();
    assert!(m.folder.is_none() && m.written_by.as_deref() == Some("Claude") && m.lines[0].text == "Café 9/10");
    let ours = serde_json::to_string(&m).unwrap();
    assert!(ours.contains(r#""created":"2026-12-25T23:46:12Z""#) && ours.contains(r#""speaker":"them""#) && ours.contains(r#""kind":"task""#) && !ours.contains("folder"));
    let numbers = |s: &str| serde_json::from_str::<serde_json::Value>(s).unwrap().as_object().unwrap().keys().cloned().collect::<Vec<_>>();
    assert_eq!(numbers(&ours), numbers(mac));
    assert_eq!(serde_json::from_str::<Meeting>(&ours).unwrap(), m);
}
#[test] fn store_keeps_typing_and_takes_outside_notes() {
    let lib = temp(); let mut s = Store::new(lib.clone());
    let (a, b) = (s.create("A").unwrap(), s.create("B").unwrap());
    s.reload();
    s.edit(&a, |m| m.edit_notes("typing now", None));
    std::thread::sleep(Duration::from_millis(20));
    for id in [&a, &b] { let mut m = lib.load(id).unwrap(); m.title = "changed outside".into(); lib.save(&m).unwrap(); }
    assert!(s.reload() && !s.reload());
    assert_eq!((s.get(&a).unwrap().notes.as_str(), s.get(&b).unwrap().title.as_str()), ("typing now", "changed outside"));
    s.flush_rested(Duration::ZERO).unwrap();
    assert_eq!(lib.load(&a).unwrap().notes, "typing now");
    s.recording = Some(a.clone());
    assert!(s.delete(&a, |_| Ok(())).is_err() && s.delete(&b, |p| std::fs::remove_file(p).map_err(|e| e.to_string())).is_ok());
    assert!(s.heard(&a, line(3.0, Speaker::You, "we open on the ninth of March")) && s.heard(&a, line(3.5, Speaker::Them, "We open on the ninth of March.")));
    assert_eq!(s.get(&a).unwrap().lines.iter().map(|l| l.speaker).collect::<Vec<_>>(), [Speaker::Them]);
    std::fs::remove_dir_all(lib.root).unwrap();
}
#[test] fn silence_is_put_back_when_windows_sends_nothing() {
    let mut c = Clock::default();
    assert_eq!(c.gap(0.1, 1600), 0); c.fed += 1600;
    assert_eq!(c.gap(0.2, 1600), 0); c.fed += 1600;
    let quiet = c.gap(5.0, 1600); // nothing played for almost five seconds
    c.fed += (quiet + 1600) as u64;
    assert!((c.fed as f64 / RATE as f64 - 5.0).abs() < 0.15, "{}", c.fed);
    assert_eq!(c.gap(5.1, 1600), 0);
}
#[test] fn resampling_keeps_length_and_tone() {
    for rate in [16_000u32, 44_100, 48_000, 96_000, 8_000] {
        let mut r = Resampler::new(rate, 2); let mut out = vec![];
        let sound: Vec<f32> = (0..rate * 2).flat_map(|i| { let s = (i as f32 / rate as f32 * 440.0 * std::f32::consts::TAU).sin() * 0.5; [s, s] }).collect();
        for c in sound.chunks(1026) { out.extend(r.push(c)); }
        assert!((out.len() as i64 - 32_000).abs() < 40, "{rate}: {}", out.len());
        let crossings = out.windows(2).filter(|w| w[0] <= 0.0 && w[1] > 0.0).count();
        assert!((878..=882).contains(&crossings), "{rate}: {crossings}");
        assert!((loudness(&out) - loudness(&sound)).abs() < 0.12, "{rate}");
    }
}
#[test] fn speech_is_cut_into_timed_sentences() {
    let toks: Vec<(f32, String)> = [(0.1, " I"), (0.2, " will"), (0.5, "."), (1.4, " Dr"), (1.5, "."), (1.7, " O"), (1.8, "mar"), (2.0, " pays"), (2.4, " $3.50"), (2.6, "."), (3.0, " Ok"), (3.1, "?")].map(|(t, s)| (t, s.to_string())).to_vec();
    let s = sentences("I will. Dr. Omar pays $3.50. Ok?", &toks, 4.0);
    assert_eq!(s.iter().map(|x| x.1.as_str()).collect::<Vec<_>>(), ["I will.", "Dr. Omar pays $3.50.", "Ok?"]);
    assert!((s[1].0 - 1.4).abs() < 0.01 && (s[2].0 - 3.0).abs() < 0.01);
    let plain = sentences("One two. Three four.", &[], 10.0);
    assert!(plain[0].0 == 0.0 && (3.5..5.0).contains(&plain[1].0));
    assert!(sentences("  ", &[], 1.0).is_empty());
}
#[test] fn downloads_are_checked() {
    let dir = std::env::temp_dir().join(new_id()); std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("src.txt"), "hello").unwrap();
    let url: &'static str = Box::leak(format!("file://{}", dir.join("src.txt").display()).into_boxed_str());
    let good = fetch::Part { name: "a.bin", url, size: 5, sha256: "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824" };
    fetch::fetch(&good, &dir, &Cancel::default(), &|_| {}).unwrap();
    assert_eq!(std::fs::read(dir.join("a.bin")).unwrap(), b"hello");
    let bad = fetch::Part { name: "b.bin", sha256: "00", ..good };
    assert!(fetch::fetch(&bad, &dir, &Cancel::default(), &|_| {}).unwrap_err().to_string().contains("checksum"));
    assert!(!dir.join("b.bin").exists() && !dir.join("b.bin.part").exists());
    std::fs::remove_dir_all(dir).unwrap();
    for m in fetch::MODELS { assert!(m.parts.iter().all(|p| p.sha256.len() == 64 && p.url.starts_with("https://")) && m.size() > 100_000_000); }
}
#[test] fn finds_programs_before_npm_wrappers() {
    let dir = std::env::temp_dir().join(new_id()); let (a, b) = (dir.join("npm"), dir.join("bin"));
    for d in [&a, &b] { std::fs::create_dir_all(d).unwrap(); }
    std::fs::write(a.join("claude.cmd"), "").unwrap();
    assert_eq!(find_in(&[a.clone(), b.clone()], "claude", &[".exe", ".cmd"]), Some(a.join("claude.cmd")));
    std::fs::write(b.join("claude.exe"), "").unwrap();
    assert_eq!(find_in(&[a, b.clone()], "claude", &[".exe", ".cmd"]), Some(b.join("claude.exe")));
    std::fs::remove_dir_all(dir).unwrap();
}
#[test] fn requests_and_commands_are_quoted() {
    assert_eq!(curl_line("data-raw", "{\"a\":\"C:\\\\x\"}\n"), "data-raw = \"{\\\"a\\\":\\\"C:\\\\\\\\x\\\"}\\n\"\n");
    let p = std::path::Path::new("C:\\Users\\A B\\notewake-mcp.exe");
    assert_eq!(connect_command(Tool::Claude, p), "claude mcp add --scope user notewake -- \"C:\\Users\\A B\\notewake-mcp.exe\"");
    assert_eq!(connect_args(Tool::Codex, p).1, ["mcp", "add", "notewake", "--", "C:\\Users\\A B\\notewake-mcp.exe"]);
}
#[test] fn names_and_money_are_tidied() {
    let names = ["Marisol Vega", "Oak Street", "SSO"].map(String::from);
    assert_eq!(tidy("We spend about$40,000. Ask Murisol, Mariso's team or Marisol.", &names), "We spend about $40,000. Ask Marisol, Mariso's team or Marisol.");
    assert_eq!(tidy("Marcel on Main Strict, ok.$18, US$5", &names), "Marcel on Main Strict, ok. $18, US$5");
}

#[test] fn people_and_companies() {
    let p = Person::read("Ana Ruiz <ana@mail.northwind.co.uk>").unwrap();
    assert_eq!((p.name.as_str(), p.company().as_deref()), ("Ana Ruiz", Some("Northwind")));
    let s = Person::read("sam.lee@gmail.com").unwrap(); assert_eq!((s.name.as_str(), s.company()), ("Sam Lee", None));
    assert_eq!(Person::read("a@tamu.edu").unwrap().company().as_deref(), Some("TAMU"));
    assert_eq!(Person::list("Ana <a@b.com>, a@b.com; Bo"), ["Ana <a@b.com>", "Bo"]);
    let a = Meeting { people: Some(vec!["Ana <a@b.com>".into()]), ..sample() }; let b = Meeting { people: Some(vec!["a@b.com".into(), "Bo".into()]), created: a.created + chrono::Duration::seconds(60), ..sample() };
    let all = [a.clone(), b.clone()];
    assert_eq!(contacts(&all).iter().map(|c| c.1.len()).collect::<Vec<_>>(), [2, 1]);
    assert_eq!(earlier(&b, &all).iter().map(|m| &m.id).collect::<Vec<_>>(), [&a.id]); assert!(earlier(&a, &all).is_empty());
}
#[test] fn pasted_transcripts() {
    let l = lines_from("[0:05] Ana Ruiz: We open Monday.\r\nYou: Great.\r\n\r\n1\r\n00:01:10,500 --> 00:01:12,000\r\nNote: the price is 15\r\nplain words");
    assert_eq!((l[0].start, l[0].text.as_str(), l[0].spoken().as_str()), (5.0, "Ana Ruiz: We open Monday.", "Ana Ruiz: We open Monday."));
    assert!(l[1].speaker == Speaker::You && l[1].text == "Great." && l[2].start == 70.0);
}
#[test] fn recipes_and_shapes() {
    let lib = temp(); assert_eq!((lib.recipes().len(), lib.shapes().len(), lib.shape("nope").name.as_str()), (16, 18, "General"));
    lib.save_own(&Extras { recipes: vec![Recipe { name: "Decisions".into(), prompt: "mine".into(), many: false }], shapes: vec![Shape { name: "Mine".into(), guide: "By colour.".into() }] }).unwrap();
    assert!(lib.recipes().len() == 16 && lib.recipes()[0].prompt == "mine" && lib.shape("mine").guide == "By colour.");
}
#[test] fn assistant_can_organise() {
    let s = notewake_kit::mcp::McpServer { library: temp() };
    let call = |name: &str, args: serde_json::Value| { let r: serde_json::Value = serde_json::from_str(&s.handle(&serde_json::json!({ "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": { "name": name, "arguments": args } }).to_string()).unwrap()).unwrap(); (r["result"]["content"][0]["text"].as_str().unwrap().to_string(), r["result"]["isError"].as_bool().unwrap()) };
    use serde_json::json;
    assert!(call("create_meeting", json!({ "title": "Kiosk", "transcript": "[0:05] Ana: The price is fifteen dollars.\nYou: Agreed.", "people": ["Ana <ana@northwind.com>"], "date": "2026-01-31T15:00:00Z" })).0.starts_with("Made"));
    let id = s.library.all()[0].id.clone();
    assert!(call("search_transcripts", json!({ "query": "price", "person": "northwind" })).0.contains("[0:05] Ana: The price"));
    assert_eq!(call("search_transcripts", json!({ "query": "price", "person": "acme" })).0, "Nobody said that.");
    call("update_meeting", json!({ "id": id, "folder": "Sales", "add_notes": "ask about tubes" }));
    let m = s.library.load(&id).unwrap(); assert_eq!((m.folder.as_deref(), m.notes.as_str(), m.title.as_str(), m.people.is_some()), (Some("Sales"), "ask about tubes", "Kiosk", true));
    assert!(call("list_people", json!({})).0.contains("Northwind")); assert_eq!(call("list_folders", json!({})).0, "- Sales: 1");
    call("save_about_me", json!({ "text": "Runs kiosks" })); assert_eq!(call("get_about_me", json!({})).0, "Runs kiosks");
    assert!(call("create_meeting", json!({ "title": "x", "date": "yesterday" })).1);
}
#[test] fn sending_out() {
    let m = Meeting { title: "=1+1".into(), blocks: vec![Block::new(Kind::Heading, "Price", None), Block::new(Kind::Task, "You: send \"it\"", None)], ..sample() };
    assert!(hook_body("http://example.com", &m).is_err() && hook_body("https://hooks.slack.com/x", &m).unwrap()["text"].as_str().unwrap().contains("*Price*") && hook_body("https://example.com/x", &m).unwrap()["tasks"].is_array());
    assert_eq!(mail_link("Subject: Hi & bye\n\nOne\nTwo", &[Person::read("a@b.com").unwrap()]).unwrap(), "mailto:a@b.com?subject=Hi%20%26%20bye&body=One%0ATwo");
    assert!(csv(&[m]).contains("\"'=1+1\""));
}
#[test] fn scraps_are_tidied() {
    assert_eq!(scrub("Here you go\nSubject: Hi\n\nThanks [0:12].\n- ME: fix the line\n- You: send me the file\n[0:34] You: I will print them.\n\n\n\n[0:21] Ana: Sure."), "Subject: Hi\n\nThanks.\n- Me: fix the line\n- You: send me the file");
    assert_eq!(scrub("- MEETING: Kiosk, ME raised it [0:24]"), "- Kiosk, You raised it [0:24]"); assert_eq!(untimed("Agreed [0:17, 0:29] today"), "Agreed today");
}
