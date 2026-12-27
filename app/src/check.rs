//! Checks from a terminal, with no window. Results go to stdout; on Windows pipe them (`| more`) to see them, because this is a windowed program.
use crate::{ear, engine, models_dir, recorder, terms, Settings};
use notewake_kit::engines::Cancel;
use notewake_kit::{clock, fetch, Library, Line, Meeting, Speaker, Writer};
use std::path::Path;
use std::time::Instant;

pub fn run(args: &[String]) -> Option<i32> {
    let a: Vec<&str> = args.iter().map(String::as_str).collect();
    let r = match a.as_slice() {
        ["--version"] => { println!("notewake {}", env!("CARGO_PKG_VERSION")); Ok(()) }
        ["--get-model", id] => get(id),
        ["--live", secs] => live(secs.parse().unwrap_or(20)),
        ["--rehearse", you, them, notes, writer, rest @ ..] => rehearse(you, them, notes, writer, rest.first().copied().unwrap_or("General"), rest.get(1).copied().unwrap_or("")),
        _ => return None,
    };
    Some(match r { Ok(()) => 0, Err(e) => { println!("FAILED {e}"); 1 } })
}
fn get(id: &str) -> Result<(), String> {
    let m = fetch::model(id); println!("{} is {} MB", m.label, m.size() / 1_000_000);
    fetch::download(m, &models_dir(), &Cancel::default(), &|_| {}).map_err(|e| e.to_string())?; println!("ready in {}", models_dir().display()); Ok(())
}
/// Records both sides for some seconds and prints what was heard.
fn live(secs: u64) -> Result<(), String> {
    let s = Settings::load(&Library::default());
    println!("microphones: {}", recorder::microphones().iter().map(|m| m.1.clone()).collect::<Vec<_>>().join(", "));
    let r = recorder::Recorder::start(recorder::Setup { model: s.model(), models: models_dir(), language: s.language.clone(), offset: 0.0, microphone: s.microphone.clone(), names: terms(&s.names, None) }, |said| match said {
        recorder::Said::Line(l) => println!("[{}] {}: {}", clock(l.start), l.speaker.label(), l.text),
        recorder::Said::Partial(w, Some(t)) => println!("        {} ... {t}", w.label()),
        recorder::Said::Partial(..) => {}
        recorder::Said::Broken(w) => println!("WARNING {w}"),
    }).map_err(|e| e.to_string())?;
    println!("listening for {secs} s. warnings: {:?}", r.warnings);
    let mut top = 0f32; for _ in 0..secs { std::thread::sleep(std::time::Duration::from_secs(1)); top = top.max(r.level()); }
    r.stop(); println!("stopped, loudest {top:.2}"); Ok(())
}
/// Two recordings and timed notes through the real recogniser and writer, saved as a meeting.
fn rehearse(you: &str, them: &str, notes: &str, writer: &str, shape: &str, names: &str) -> Result<(), String> {
    let lib = Library::default(); let mut s = Settings::load(&lib); s.writer = writer.into();
    let t0 = Instant::now(); let e = |e: notewake_kit::Fail| e.to_string(); let never = Cancel::default();
    let ear = ear::Ear::open(s.model(), &models_dir(), &s.language, terms(names, None)).map_err(e)?; println!("{} opened in {:.1}s", s.model().label, t0.elapsed().as_secs_f32());
    let t0 = Instant::now();
    let (a, b) = (ear::transcribe(Path::new(you), Speaker::You, &ear, &never, &|_| {}).map_err(e)?, ear::transcribe(Path::new(them), Speaker::Them, &ear, &never, &|_| {}).map_err(e)?);
    println!("transcribed {:.0}s x2 in {:.1}s", b.duration, t0.elapsed().as_secs_f32());
    let mut m = Meeting { duration: a.duration.max(b.duration), ..Meeting::new("") };
    m.lines = a.lines.into_iter().chain(b.lines).collect::<Vec<Line>>(); m.lines.sort_by(|a, b| a.start.total_cmp(&b.start));
    m.levels = (0..a.levels.len().max(b.levels.len())).map(|i| a.levels.get(i).copied().unwrap_or(0.0).max(b.levels.get(i).copied().unwrap_or(0.0))).collect();
    for l in std::fs::read_to_string(notes).map_err(|e| e.to_string())?.lines() { // "12 text": typed at 12 s
        if let Some((t, text)) = l.split_once(' ') { let n = if m.notes.is_empty() { text.to_string() } else { format!("{}\n{text}", m.notes) }; m.edit_notes(&n, t.parse().ok()); }
    }
    println!("\nTRANSCRIPT\n{}", m.transcript());
    if writer != "none" {
        let t1 = Instant::now(); let engine = engine(&s, never).map_err(e)?; let w = Writer { engine: &*engine, names: terms(names, Some(&m)) };
        m.blocks = w.finish(&m, &notewake_kit::Library::default().shape(shape).guide, &|_| {}).map_err(e)?; m.title = w.title(&m).map_err(e)?; m.written_by = Some(engine.name());
        println!("\nwritten in {:.1}s\n\nNOTES\n{}\n\nASK\n{}", t1.elapsed().as_secs_f32(), m.markdown(), w.ask("What is still undecided?", &[m.clone()]).map_err(e)?);
    }
    lib.save(&m).map_err(|e| e.to_string())?; println!("\nsaved {}", m.id); Ok(())
}
