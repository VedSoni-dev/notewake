#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]
mod check;
#[cfg(all(debug_assertions, target_os = "macos"))] mod dev;
mod ear;
mod gate;
mod publik;
mod recorder;

pub use notewake_kit::engines::quiet;
use notewake_kit::engines::{self, Cancel, CommandEngine, HttpEngine, OllamaEngine, Tool};
use notewake_kit::store::Store;
use notewake_kit::{fetch, library, writer, Engine, Fail, Library, Meeting, Speaker, Template, Writer};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Mutex, MutexGuard};
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter, Manager, State, WebviewUrl, WebviewWindowBuilder, WindowEvent};
use tauri_plugin_dialog::DialogExt;

#[derive(Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct Settings {
    /// Empty until the person has picked who writes: nothing is sent anywhere before that.
    pub writer: String, pub shape: String, pub language: String, pub microphone: String, pub names: String, pub speech: String, pub ollama: String,
}
impl Settings {
    fn file(l: &Library) -> PathBuf { l.root.join("settings.json") }
    pub fn load(l: &Library) -> Self {
        let mut s: Settings = std::fs::read(Settings::file(l)).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        if s.language.is_empty() { s.language = "en".into(); }
        if s.shape.is_empty() { s.shape = "General".into(); }
        s
    }
    fn save(&self, l: &Library) -> Result<(), String> { std::fs::write(Settings::file(l), serde_json::to_vec_pretty(self).unwrap()).map_err(|e| format!("Could not save settings: {e}")) }
    /// The chosen speech model, or the one that suits the language.
    pub fn model(&self) -> &'static fetch::Model {
        if self.speech.is_empty() { fetch::MODELS.iter().find(|m| m.languages.contains(&self.language.as_str())).unwrap_or(&fetch::MODELS[0]) } else { fetch::model(&self.speech) }
    }
}

struct Live { id: String, recorder: recorder::Recorder, base: f64, began: Instant }
impl Live { fn elapsed(&self) -> f64 { self.base + self.began.elapsed().as_secs_f64() } }

pub struct App {
    store: Mutex<Store>, settings: Mutex<Settings>, live: Mutex<Option<Live>>, starting: AtomicBool, stopping: AtomicBool,
    /// What the app is working on, with the switch that stops it.
    work: Mutex<Option<(String, Cancel)>>,
    pub gate: Mutex<Option<Value>>, pub press: Mutex<Option<mpsc::Sender<String>>>, open: AtomicBool,
}
type Res<T = ()> = Result<T, String>;

/// Speech models are big and can be fetched again, so they stay out of the roaming folder that holds the meetings.
pub fn models_dir() -> PathBuf {
    let env = |n: &str| std::env::var_os(n).filter(|v| !v.is_empty()).map(PathBuf::from);
    env("NOTEWAKE_MODELS").or_else(|| env("LOCALAPPDATA").map(|d| d.join("com.vedsoni.notewake").join("models"))).unwrap_or_else(|| Library::default().root.join("models"))
}
fn server_path() -> PathBuf { std::env::current_exe().unwrap_or_default().with_file_name(if cfg!(windows) { "notewake-mcp.exe" } else { "notewake-mcp" }) }

impl App {
    fn store(&self) -> MutexGuard<'_, Store> { self.store.lock().unwrap() }
    fn meeting(&self, id: &str) -> Res<Meeting> { self.store().get(id).cloned().ok_or_else(|| "No meeting has that id.".into()) }
    fn names(&self, m: Option<&Meeting>) -> Vec<String> {
        let own = self.settings.lock().unwrap().names.clone();
        terms(&own, m)
    }
    fn begin(&self, app: &AppHandle, label: impl Into<String>) -> Res<Cancel> {
        let mut w = self.work.lock().unwrap();
        if let Some((l, _)) = &*w { return Err(format!("Notewake is still busy: {l}.")); }
        let c = Cancel::default(); let label = label.into(); *w = Some((label.clone(), c.clone()));
        let _ = app.emit("busy", json!({ "label": label, "progress": 0 })); Ok(c)
    }
    fn done(&self, app: &AppHandle) { *self.work.lock().unwrap() = None; let _ = app.emit("busy", Value::Null); }
}
/// Names from Settings, plus capitalised words in this meeting's title and typed notes.
pub fn terms(own: &str, m: Option<&Meeting>) -> Vec<String> {
    let mut out: Vec<String> = own.split([',', '\n']).map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).collect();
    if let Some(m) = m { out.extend(format!("{} {}", m.title, m.notes).split(|c: char| !c.is_alphanumeric()).filter(|w| w.chars().count() > 2 && w.starts_with(char::is_uppercase)).map(String::from)); }
    let mut seen = std::collections::HashSet::new(); out.retain(|s| seen.insert(s.clone())); out.truncate(100); out
}
pub fn engine(s: &Settings, cancel: Cancel) -> Result<Box<dyn Engine>, Fail> {
    Ok(match s.writer.as_str() {
        "claude" => Box::new(CommandEngine::new(Tool::Claude, cancel)?),
        "codex" => Box::new(CommandEngine::new(Tool::Codex, cancel)?),
        "publik" => {
            let c = publik::read_credential().ok_or_else(|| Fail::say("Sign in with publik first."))?;
            Box::new(HttpEngine { name: "publik".into(), base: c["base_url"].as_str().map(String::from).unwrap_or_else(publik::default_base_url), key: c["key"].as_str().unwrap_or("").into(), model: publik::MODELS[1].into(), cancel })
        }
        "ollama" => {
            let have = engines::ollama_models().ok_or_else(|| Fail::say("Ollama is not running on this PC. Start it, or pick another writer."))?;
            let model = have.iter().find(|m| **m == s.ollama).or(have.first()).ok_or_else(|| Fail::say("Ollama has no model yet. Run \"ollama pull qwen3:4b\" in a terminal, or pick another writer."))?;
            Box::new(OllamaEngine { base: engines::ollama_base(), model: model.clone(), cancel })
        }
        _ => return Err(Fail::say("Pick who finishes your notes first.")),
    })
}
fn problem(app: &AppHandle, text: impl std::fmt::Display) { let _ = app.emit("problem", text.to_string()); }
fn changed(app: &AppHandle, id: Option<&str>) { let _ = app.emit("changed", id); }
fn fail(app: &AppHandle, e: Fail) {
    match e {
        Fail::Cancelled => {}
        Fail::Message(m) => problem(app, m),
        Fail::Payment(body) => {
            let app = app.clone();
            std::thread::spawn(move || {
                let e = &body["error"];
                let mut message = publik::top_up_url_from_402(&body).0;
                if let Some(why) = e["why"].as_str() { message = format!("Why you may need credit: {why}\n{message}"); }
                let mut ui = gate::Gate { app: app.clone(), message: Some(message) };
                let (choice, _) = publik::offer_plan(&mut ui, Some(&body));
                let state = app.state::<App>();
                // Notewake has no key of its own to enter: "my own" means a writer the person already has.
                if choice.as_deref() == Some("own_key") { let mut s = state.settings.lock().unwrap(); s.writer.clear(); let _ = s.save(&state.store().library); }
                *state.gate.lock().unwrap() = None; let _ = app.emit("gate", Value::Null); let _ = app.emit("settings", ());
            });
        }
    }
}

// ---- reading ----
#[tauri::command] fn boot(s: State<App>) -> Value {
    let live = s.live.lock().unwrap().as_ref().map(|l| json!({ "id": l.id, "elapsed": l.elapsed() }));
    json!({ "open": s.open.load(Ordering::SeqCst), "gate": *s.gate.lock().unwrap(), "live": live, "version": env!("CARGO_PKG_VERSION"), "templates": Template::ALL.map(|t| t.1), "windows": cfg!(windows) })
}
#[tauri::command] fn rows(s: State<App>, query: String) -> Value {
    let st = s.store();
    let row = |m: &Meeting| json!({ "id": m.id, "title": m.display_title(), "created": notewake_kit::iso(&m.created), "duration": m.duration, "folder": m.folder, "finished": !m.blocks.is_empty() });
    let list: Vec<Value> = if query.trim().is_empty() { st.meetings.iter().map(row).collect() } else { library::rank(&query, &st.meetings, 50).iter().map(|h| row(h.meeting)).collect() };
    json!({ "rows": list, "folders": st.folders(), "total": st.meetings.len() })
}
#[tauri::command] fn meeting(s: State<App>, id: String) -> Res<Meeting> { s.meeting(&id) }
#[tauri::command] fn markdown(s: State<App>, id: String) -> Res<String> { Ok(s.meeting(&id)?.markdown()) }

// ---- editing ----
#[tauri::command] fn create(app: AppHandle, s: State<App>, title: String) -> Res<String> { let id = s.store().create(&title)?; changed(&app, None); Ok(id) }
#[tauri::command] fn edit_notes(s: State<App>, id: String, text: String) {
    let now = s.live.lock().unwrap().as_ref().filter(|l| l.id == id).map(Live::elapsed);
    s.store().edit(&id, |m| m.edit_notes(&text, now));
}
#[tauri::command] fn set_title(app: AppHandle, s: State<App>, id: String, title: String) { s.store().edit(&id, |m| m.title = title); let _ = app.emit("rows", ()); }
#[tauri::command] fn set_folder(app: AppHandle, s: State<App>, id: String, folder: Option<String>) {
    s.store().edit(&id, |m| m.folder = folder.map(|f| f.trim().to_string()).filter(|f| !f.is_empty())); let _ = app.emit("rows", ());
}
#[tauri::command] fn toggle_task(s: State<App>, id: String, block: String) { s.store().edit(&id, |m| if let Some(b) = m.blocks.iter_mut().find(|b| b.id == block) { b.done = !b.done; }); }
#[tauri::command(async)] fn remove(app: AppHandle, s: State<App>, id: String) -> Res {
    s.store().delete(&id, |p| trash::delete(p).map_err(|e| format!("Could not move it to the Recycle Bin: {e}")))?; changed(&app, None); Ok(())
}
#[tauri::command(async)] fn export(app: AppHandle, s: State<App>, id: String) -> Res {
    let m = s.meeting(&id)?;
    let name: String = m.display_title().chars().map(|c| if "<>:\"/\\|?*".contains(c) || c.is_control() { '-' } else { c }).collect();
    let Some(p) = app.dialog().file().set_file_name(format!("{}.md", name.trim_end_matches(['.', ' ']))).add_filter("Markdown", &["md"]).blocking_save_file() else { return Ok(()) };
    std::fs::write(p.into_path().map_err(|e| e.to_string())?, m.markdown()).map_err(|e| format!("Could not save the file: {e}"))
}

// ---- recording ----
#[tauri::command(async)] fn record(app: AppHandle, s: State<App>, id: Option<String>) -> Res<String> {
    if s.live.lock().unwrap().is_some() || s.starting.swap(true, Ordering::SeqCst) { return Err("Notewake is already recording.".into()); }
    let r = start(&app, &s, id); s.starting.store(false, Ordering::SeqCst); r
}
fn start(app: &AppHandle, s: &App, id: Option<String>) -> Res<String> {
    let set = s.settings.lock().unwrap().clone();
    if !set.model().ready(&models_dir()) { let _ = app.emit("need-model", ()); return Err(String::new()); }
    let id = match id { Some(id) => id, None => s.store().create("")? };
    let base = s.meeting(&id)?.duration; let names = terms(&set.names, None);
    let (handle, who) = (app.clone(), id.clone());
    let recorder = recorder::Recorder::start(recorder::Setup { model: set.model(), models: models_dir(), language: set.language, offset: base, microphone: set.microphone, names }, move |said| {
        let s = handle.state::<App>();
        match said {
            recorder::Said::Partial(sp, text) => { let _ = handle.emit("partial", json!({ "id": who, "speaker": sp, "text": text })); }
            recorder::Said::Line(l) => if s.store().heard(&who, l) { changed(&handle, Some(&who)); },
            recorder::Said::Broken(w) => { problem(&handle, w); let h = handle.clone(); std::thread::spawn(move || { let _ = finish_recording(&h); }); }
        }
    }).map_err(|e| e.to_string())?;
    if !recorder.warnings.is_empty() { problem(app, recorder.warnings.join("\n")); }
    s.store().recording = Some(id.clone());
    *s.live.lock().unwrap() = Some(Live { id: id.clone(), recorder, base, began: Instant::now() });
    let _ = app.emit("live", json!({ "id": id, "elapsed": base })); changed(app, Some(&id));
    Ok(id)
}
/// Returns the meeting's id once every spoken word has been read.
fn finish_recording(app: &AppHandle) -> Res<Option<String>> {
    let s = app.state::<App>();
    let Some(live) = s.live.lock().unwrap().take() else { return Ok(None) };
    s.stopping.store(true, Ordering::SeqCst);
    let _ = app.emit("live", json!({ "id": live.id, "elapsed": live.elapsed(), "stopping": true }));
    let (id, elapsed) = (live.id.clone(), live.elapsed());
    live.recorder.stop();
    let saved = { let mut st = s.store(); st.edit(&id, |m| m.duration = elapsed); st.recording = None; st.flush(&id) };
    s.stopping.store(false, Ordering::SeqCst);
    let _ = app.emit("live", Value::Null); changed(app, Some(&id));
    saved.map(|_| Some(id))
}
#[tauri::command(async)] fn stop(app: AppHandle, s: State<App>) -> Res {
    if let Some(id) = finish_recording(&app)? { if !s.meeting(&id)?.lines.is_empty() { return write(app.clone(), s, id); } }
    Ok(())
}
#[tauri::command(async)] fn stop_and_close(app: AppHandle) { let _ = finish_recording(&app); app.exit(0); }
#[tauri::command(async)] fn import(app: AppHandle, s: State<App>) -> Res<Option<String>> {
    let set = s.settings.lock().unwrap().clone();
    if !set.model().ready(&models_dir()) { let _ = app.emit("need-model", ()); return Ok(None); }
    let Some(p) = app.dialog().file().add_filter("Recordings", &["wav", "mp3", "m4a", "mp4", "aac", "flac", "ogg"]).blocking_pick_file() else { return Ok(None) };
    let p = p.into_path().map_err(|e| e.to_string())?;
    let cancel = s.begin(&app, "Transcribing on this PC")?;
    let made = s.store().create(&p.file_stem().unwrap_or_default().to_string_lossy());
    let id = match made { Ok(id) => id, Err(e) => { s.done(&app); return Err(e); } };
    changed(&app, None);
    let (handle, me) = (app.clone(), id.clone());
    std::thread::spawn(move || {
        let s = handle.state::<App>();
        let r = ear::Ear::open(set.model(), &models_dir(), &set.language, terms(&set.names, None)).and_then(|e| ear::transcribe(&p, Speaker::Them, &e, &cancel, &|f| { let _ = handle.emit("busy", json!({ "label": "Transcribing on this PC", "progress": f })); }));
        s.done(&handle);
        match r {
            Ok(r) => { { let mut st = s.store(); st.edit(&me, |m| { m.lines = r.lines; m.duration = r.duration; m.levels = r.levels; }); let _ = st.flush(&me); } changed(&handle, Some(&me)); if let Err(e) = write(handle.clone(), s, me) { problem(&handle, e); } }
            Err(e) => fail(&handle, e),
        }
    });
    Ok(Some(id))
}
#[tauri::command(async)] fn microphones() -> Value { recorder::microphones().into_iter().map(|(id, name)| json!({ "id": id, "name": name })).collect() }

// ---- writing ----
#[tauri::command(async)] fn write(app: AppHandle, s: State<App>, id: String) -> Res {
    let set = s.settings.lock().unwrap().clone();
    if set.writer.is_empty() { let _ = app.emit("need-writer", &id); return Ok(()); }
    let m = s.meeting(&id)?; let names = s.names(Some(&m));
    let label = format!("Finishing your notes with {}", writer_label(&set.writer));
    let cancel = s.begin(&app, label.clone())?;
    std::thread::spawn(move || {
        let s = app.state::<App>();
        let r = (|| {
            let e = engine(&set, cancel.clone())?;
            let w = Writer { engine: &*e, names };
            let blocks = w.finish(&m, Template::named(&set.shape), &|p| { let _ = app.emit("busy", json!({ "label": label, "progress": p })); })?;
            let title = if m.title.trim().is_empty() { match w.title(&m) { Err(Fail::Cancelled) => return Err(Fail::Cancelled), t => t.unwrap_or_default() } } else { m.title.clone() };
            if cancel.load(Ordering::SeqCst) { return Err(Fail::Cancelled); }
            Ok((blocks, title, e.name()))
        })();
        s.done(&app);
        match r {
            Ok((blocks, title, by)) => {
                let saved = { let mut st = s.store(); st.edit(&id, |m| { m.blocks = blocks; m.written_by = Some(by); if m.title.trim().is_empty() { m.title = title; } }); st.flush(&id) };
                if let Err(e) = saved { problem(&app, e); }
                let _ = app.emit("finished", &id); changed(&app, Some(&id));
            }
            Err(e) => fail(&app, e),
        }
    });
    Ok(())
}
fn writer_label(w: &str) -> &str { match w { "claude" => "Claude", "codex" => "Codex", "ollama" => "this PC", w => w } }
#[tauri::command(async)] fn ask(app: AppHandle, s: State<App>, question: String, id: Option<String>) -> Res<Option<String>> {
    let set = s.settings.lock().unwrap().clone();
    let pool: Vec<Meeting> = {
        let st = s.store();
        match &id {
            Some(id) => st.get(id).cloned().into_iter().collect(),
            None => { if let Some(known) = writer::owed(&question, &st.meetings) { return Ok(Some(known)); } library::rank(&question, &st.meetings, 4).iter().map(|h| h.meeting.clone()).collect() }
        }
    };
    if pool.is_empty() { return Ok(Some("None of your meetings mention that.".into())); }
    if let Some(known) = writer::owed(&question, &pool) { return Ok(Some(known)); }
    if set.writer.is_empty() { let _ = app.emit("need-writer", ""); return Ok(None); }
    let cancel = s.begin(&app, if pool.len() == 1 { "Reading this meeting".to_string() } else { format!("Reading {} meetings", pool.len()) })?;
    let r = engine(&set, cancel).and_then(|e| Writer::new(&*e).ask(&question, &pool));
    s.done(&app);
    match r { Ok(a) => Ok(Some(a)), Err(e) => { fail(&app, e); Ok(None) } }
}
#[tauri::command] fn cancel(s: State<App>) { if let Some((_, c)) = &*s.work.lock().unwrap() { c.store(true, Ordering::SeqCst); } }

// ---- settings ----
#[tauri::command] fn settings(s: State<App>) -> Value {
    let set = s.settings.lock().unwrap().clone(); let dir = models_dir();
    let models: Vec<Value> = fetch::MODELS.iter().map(|m| json!({ "id": m.id, "label": m.label, "detail": m.detail, "size": m.size(), "ready": m.ready(&dir), "languages": m.languages })).collect();
    json!({ "settings": set, "models": models, "speech": set.model().id, "meetings": s.store().library.folder(), "modelsFolder": dir,
        "commands": { "claude": engines::connect_command(Tool::Claude, &server_path()), "codex": engines::connect_command(Tool::Codex, &server_path()) } })
}
/// What is installed on this PC. Asks Ollama, so it can take a moment.
#[tauri::command(async)] fn writers() -> Value {
    json!({ "claude": engines::find("claude").is_some(), "codex": engines::find("codex").is_some(), "publik": publik::read_credential().is_some(), "ollama": engines::ollama_models() })
}
#[tauri::command] fn save_settings(app: AppHandle, s: State<App>, settings: Settings) -> Res {
    if settings.writer == "publik" { publik::set_choice(Some("publik")); }
    settings.save(&s.store().library)?; *s.settings.lock().unwrap() = settings; let _ = app.emit("settings", ()); Ok(())
}
#[tauri::command(async)] fn download(app: AppHandle, s: State<App>, id: String) -> Res<bool> {
    let m = fetch::model(&id); let cancel = s.begin(&app, format!("Downloading {}", m.label))?;
    let total = m.size() as f64;
    let r = fetch::download(m, &models_dir(), &cancel, &|n| { let _ = app.emit("busy", json!({ "label": format!("Downloading {}", m.label), "progress": n as f64 / total, "model": m.id })); });
    s.done(&app); let _ = app.emit("settings", ());
    match r { Ok(()) => Ok(true), Err(Fail::Cancelled) => Ok(false), Err(e) => Err(e.to_string()) }
}
#[tauri::command(async)] fn remove_model(app: AppHandle, s: State<App>, id: String) -> Res {
    if s.live.lock().unwrap().is_some() { return Err("Stop recording first.".into()); }
    std::fs::remove_dir_all(models_dir().join(fetch::model(&id).id)).map_err(|e| e.to_string())?; let _ = app.emit("settings", ()); Ok(())
}
#[tauri::command(async)] fn connect(tool: String) -> String { engines::connect(if tool == "claude" { Tool::Claude } else { Tool::Codex }, &server_path()) }
/// Only these two places can be opened, so nothing in the window can open an arbitrary address.
#[tauri::command(async)] fn reveal(s: State<App>, what: String) -> Res {
    let folder = s.store().library.folder();
    let (program, target): (&str, std::ffi::OsString) = match what.as_str() {
        "meetings" => (if cfg!(windows) { "explorer" } else { "open" }, folder.into()),
        "microphone" => ("explorer", "ms-settings:privacy-microphone".into()),
        _ => return Err("Unknown place.".into()),
    };
    quiet(program).arg(target).spawn().map(|_| ()).map_err(|e| e.to_string())
}
#[tauri::command] fn press(s: State<App>, action: String) { if let Some(p) = &*s.press.lock().unwrap() { let _ = p.send(action); } }

/// Windows 11 can colour the title bar, so it reads as part of the sidebar. Windows 10 ignores this.
#[cfg(windows)] fn tint(w: &tauri::WebviewWindow) {
    let dark = matches!(w.theme(), Ok(tauri::Theme::Dark));
    let rgb: u32 = if dark { 0x0C1116 } else { 0xEDF2F6 };
    let bgr = (rgb & 0xFF) << 16 | (rgb & 0xFF00) | rgb >> 16;
    if let Ok(h) = w.hwnd() { unsafe { windows_sys::Win32::Graphics::Dwm::DwmSetWindowAttribute(h.0 as _, 35, &bgr as *const u32 as *const _, 4); } }
}
#[cfg(not(windows))] fn tint(_: &tauri::WebviewWindow) {}

fn main() {
    if std::env::var_os("PUBLIK_SELF_TEST").is_some() { println!("{}", publik::self_test()); return; }
    // A windowed program has nowhere to print, so a crash leaves a note. It holds the place in the code, never what was said.
    std::panic::set_hook(Box::new(|p| {
        let text = format!("Notewake {} stopped at {}\n{}\n", env!("CARGO_PKG_VERSION"), p.location().map(|l| l.to_string()).unwrap_or_default(), std::backtrace::Backtrace::force_capture());
        eprintln!("{text}"); if let Some(d) = models_dir().parent() { let _ = std::fs::create_dir_all(d); let _ = std::fs::write(d.join("crash.txt"), text); }
    }));
    let args: Vec<String> = std::env::args().skip(1).collect();
    if let Some(code) = check::run(&args) { std::process::exit(code); }

    let library = Library::default(); let chosen = Settings::load(&library);
    // As on the Mac, a development build opens without the sign-in. NOTEWAKE_GATE=1 shows it.
    let gated = !cfg!(debug_assertions) || std::env::var_os("NOTEWAKE_GATE").is_some();
    let state = App { store: Mutex::new(Store::new(library)), settings: Mutex::new(chosen), live: Mutex::new(None), starting: AtomicBool::new(false), stopping: AtomicBool::new(false),
        work: Mutex::new(None), gate: Mutex::new(None), press: Mutex::new(None), open: AtomicBool::new(!gated) };

    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| if let Some(w) = app.get_webview_window("main") { let _ = w.unminimize(); let _ = w.set_focus(); }))
        .plugin(tauri_plugin_dialog::init())
        .manage(state)
        .invoke_handler(tauri::generate_handler![boot, rows, meeting, markdown, create, edit_notes, set_title, set_folder, toggle_task, remove, export, record, stop, stop_and_close, import, microphones,
            write, ask, cancel, settings, writers, save_settings, download, remove_model, connect, reveal, press])
        .setup(move |app| {
            let w = WebviewWindowBuilder::new(app, "main", WebviewUrl::default()).title("Notewake").inner_size(1240.0, 780.0).min_inner_size(900.0, 560.0).center()
                .on_navigation(|u| matches!(u.scheme(), "tauri" | "about") || u.host_str() == Some("tauri.localhost")).build()?;
            tint(&w);
            let (handle, win) = (app.handle().clone(), w.clone());
            w.on_window_event(move |e| match e {
                WindowEvent::ThemeChanged(_) => tint(&win),
                WindowEvent::CloseRequested { api, .. } => {
                    let s = handle.state::<App>();
                    if s.live.lock().unwrap().is_some() || s.stopping.load(Ordering::SeqCst) { api.prevent_close(); let _ = handle.emit("closing", ()); }
                    else if let Some((_, c)) = &*s.work.lock().unwrap() { c.store(true, Ordering::SeqCst); }
                }
                _ => {}
            });
            if gated {
                let handle = app.handle().clone();
                std::thread::spawn(move || {
                    publik::ensure_signed_in(&mut gate::Gate { app: handle.clone(), message: None });
                    let s = handle.state::<App>(); *s.gate.lock().unwrap() = None; s.open.store(true, Ordering::SeqCst);
                    let _ = handle.emit("gate", Value::Null); let _ = handle.emit("open", ());
                });
            }
            #[cfg(all(debug_assertions, target_os = "macos"))] dev::start(app.handle().clone());
            let handle = app.handle().clone();
            std::thread::spawn(move || {
                let mut second = Instant::now(); let mut beats = 0u64;
                loop {
                    std::thread::sleep(Duration::from_millis(100));
                    let s = handle.state::<App>();
                    if second.elapsed() >= Duration::from_secs(1) {
                        second += Duration::from_secs(1); beats += 1;
                        let now = s.live.lock().unwrap().as_ref().map(|l| (l.id.clone(), l.elapsed(), l.recorder.level()));
                        if let Some((id, elapsed, level)) = now {
                            { let mut st = s.store(); st.edit(&id, |m| { m.duration = elapsed; m.levels.push(level); }); if beats % 10 == 0 { if let Err(e) = st.flush(&id) { problem(&handle, e); } } } // a crash loses at most ten seconds
                            let _ = handle.emit("tick", json!({ "id": id, "elapsed": elapsed, "level": level }));
                        }
                        // Picks up notes that Claude or Codex saved through the MCP server.
                        if s.store().reload() { changed(&handle, None); }
                    }
                    let r = s.store().flush_rested(Duration::from_millis(350)); if let Err(e) = r { problem(&handle, e); }
                }
            });
            Ok(())
        })
        .build(tauri::generate_context!()).expect("Notewake could not open its window")
        .run(|app, e| if let tauri::RunEvent::Exit = e { let _ = app.state::<App>().store().flush_rested(Duration::ZERO); });
}
