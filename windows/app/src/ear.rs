//! On-device speech recognition through sherpa-onnx. Sound goes in, timed text comes out, and the sound is dropped.
use notewake_kit::fetch::{Family, Model};
use notewake_kit::lane::{loudness, sentences, tidy, RATE};
use notewake_kit::{Fail, Line, Speaker};
use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

type Text = extern "C" fn(*mut c_void, *const c_char, *const *const c_char, *const f32, c_int);
type Speech = extern "C" fn(*mut c_void, c_int, *const f32, c_int);
extern "C" {
    fn nw_load(runtime: *const c_char, api: *const c_char, err: *mut c_char, n: c_int) -> c_int;
    fn nw_recognizer(whisper: c_int, enc: *const c_char, dec: *const c_char, join: *const c_char, tokens: *const c_char, lang: *const c_char, threads: c_int) -> *const c_void;
    fn nw_recognizer_free(r: *const c_void);
    fn nw_decode(r: *const c_void, s: *const f32, n: c_int, give: Text, ctx: *mut c_void);
    fn nw_vad(model: *const c_char) -> *const c_void;
    fn nw_vad_free(v: *const c_void);
    fn nw_vad_feed(v: *const c_void, s: *const f32, n: c_int);
    fn nw_vad_speaking(v: *const c_void) -> c_int;
    fn nw_vad_flush(v: *const c_void);
    fn nw_vad_next(v: *const c_void, give: Speech, ctx: *mut c_void) -> c_int;
}

/// The two libraries sit beside the exe. In development on the Mac they come from vendor/mac.
fn libraries() -> (PathBuf, PathBuf) {
    #[cfg(windows)] {
        let dir = std::env::current_exe().ok().and_then(|p| p.parent().map(Path::to_path_buf)).unwrap_or_default();
        (dir.join("onnxruntime.dll"), dir.join("sherpa-onnx-c-api.dll"))
    }
    #[cfg(not(windows))] {
        let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../vendor/mac");
        (dir.join("libonnxruntime.dylib"), dir.join("libsherpa-onnx-c-api.dylib"))
    }
}
fn c(p: &Path) -> CString { CString::new(p.to_string_lossy().as_bytes()).unwrap_or_default() }
fn load() -> Result<(), Fail> {
    static ONE: Mutex<()> = Mutex::new(());
    let _one = ONE.lock().unwrap();
    let (a, b) = libraries(); let mut err = [0 as c_char; 512];
    if unsafe { nw_load(c(&a).as_ptr(), c(&b).as_ptr(), err.as_mut_ptr(), 512) } == 0 { return Ok(()); }
    Err(Fail::say(format!("The speech engine did not open. Install Notewake again. ({})", unsafe { CStr::from_ptr(err.as_ptr()) }.to_string_lossy())))
}

pub struct Ear { rec: *const c_void, vad_model: PathBuf, names: Vec<String> }
unsafe impl Send for Ear {}
pub struct Heard { pub text: String, pub tokens: Vec<(f32, String)> }

impl Ear {
    pub fn open(m: &Model, root: &Path, language: &str, names: Vec<String>) -> Result<Ear, Fail> {
        if !m.ready(root) { return Err(Fail::say("The speech model is not downloaded yet.")); }
        load()?;
        let f = |e: &str| c(&m.file(root, e));
        let whisper = m.family == Family::Whisper;
        let lang = CString::new(if m.languages == ["en"] { "en" } else { language }).unwrap_or_default();
        // Half the processor at most, so the call itself stays smooth.
        let threads = (std::thread::available_parallelism().map(|n| n.get()).unwrap_or(4) / 2).clamp(1, 6) as c_int;
        let join = if whisper { CString::default() } else { f("joiner.int8.onnx") };
        let rec = unsafe { nw_recognizer(whisper as c_int, f("encoder.int8.onnx").as_ptr(), f("decoder.int8.onnx").as_ptr(), join.as_ptr(), f("tokens.txt").as_ptr(), lang.as_ptr(), threads) };
        if rec.is_null() { return Err(Fail::say("The speech model did not open. Remove it in Settings and download it again.")); }
        Ok(Ear { rec, vad_model: m.file(root, "silero_vad.onnx"), names })
    }
    pub fn read(&self, sound: &[f32]) -> Heard {
        extern "C" fn give(ctx: *mut c_void, text: *const c_char, tokens: *const *const c_char, times: *const f32, n: c_int) {
            let out = unsafe { &mut *(ctx as *mut Heard) };
            let s = |p: *const c_char| if p.is_null() { String::new() } else { unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned() };
            out.text = s(text).trim().to_string();
            out.tokens = (0..n as usize).map(|i| unsafe { (*times.add(i), s(*tokens.add(i))) }).collect();
        }
        let mut out = Heard { text: String::new(), tokens: vec![] };
        // A breath of silence on both sides: models drop a word that starts on the very first sample.
        const PAD: usize = RATE / 5;
        let mut padded = vec![0.0; sound.len() + 2 * PAD]; padded[PAD..PAD + sound.len()].copy_from_slice(sound);
        unsafe { nw_decode(self.rec, padded.as_ptr(), padded.len() as c_int, give, &mut out as *mut Heard as *mut c_void) };
        for t in &mut out.tokens { t.0 = (t.0 - 0.2).max(0.0); }
        if noise(&out.text) { out.text.clear(); }
        out
    }
}
impl Drop for Ear { fn drop(&mut self) { unsafe { nw_recognizer_free(self.rec) } } }

/// What Whisper writes for a cough or a keyboard: "[BLANK_AUDIO]", "(typing)", or nothing but marks.
fn noise(t: &str) -> bool { !t.chars().any(char::is_alphanumeric) || (t.starts_with(['[', '(']) && t.ends_with([']', ')'])) }

/// One voice: finds where speech starts and stops, and has each stretch read.
pub struct Lane { pub speaker: Speaker, vad: *const c_void, pub fed: u64, open: Vec<f32>, fresh: usize, recent: Vec<f32>, ended: usize }
unsafe impl Send for Lane {}
impl Lane {
    pub fn new(speaker: Speaker, ear: &Ear) -> Result<Lane, Fail> {
        let vad = unsafe { nw_vad(c(&ear.vad_model).as_ptr()) };
        if vad.is_null() { return Err(Fail::say("The speech model did not open. Remove it in Settings and download it again.")); }
        Ok(Lane { speaker, vad, fed: 0, open: vec![], fresh: 0, recent: vec![], ended: 0 })
    }
    pub fn hear(&mut self, sound: &[f32], ear: &Ear, offset: f64, out: &mut dyn FnMut(Line)) {
        for s in sound.chunks(RATE / 10) {
            unsafe { nw_vad_feed(self.vad, s.as_ptr(), s.len() as c_int) };
            self.fed += s.len() as u64;
            self.open.extend_from_slice(s);
            self.recent.extend_from_slice(s);
            if self.recent.len() > 40 * RATE { self.recent.drain(..10 * RATE); }
            if unsafe { nw_vad_speaking(self.vad) } == 0 { let extra = self.open.len().saturating_sub(RATE / 2); self.open.drain(..extra); self.fresh = 0; } else { self.fresh += s.len(); }
            self.take(ear, offset, out);
        }
    }
    fn take(&mut self, ear: &Ear, offset: f64, out: &mut dyn FnMut(Line)) {
        extern "C" fn give(ctx: *mut c_void, start: c_int, s: *const f32, n: c_int) { unsafe { *(ctx as *mut (i32, Vec<f32>)) = (start, std::slice::from_raw_parts(s, n as usize).to_vec()) } }
        let mut seg = (0i32, vec![]);
        while unsafe { nw_vad_next(self.vad, give, &mut seg as *mut _ as *mut c_void) } != 0 {
            // The detector notices speech a little late and clips a soft first word, so start up to 0.4 s earlier, never inside the stretch before.
            let (begin, end) = (seg.0.max(0) as usize, seg.0.max(0) as usize + seg.1.len());
            let kept = self.fed as usize - self.recent.len();
            let lead = begin.saturating_sub(RATE * 2 / 5).max(self.ended).max(kept).min(begin);
            self.ended = end;
            let sound = [if begin >= kept { &self.recent[lead - kept..begin - kept] } else { &[] }, &seg.1[..]].concat();
            let start = offset + lead as f64 / RATE as f64;
            let h = ear.read(&sound);
            for (at, text) in sentences(&h.text, &h.tokens, sound.len() as f64 / RATE as f64).into_iter().filter(|x| !noise(&x.1)) { out(Line::new(start + at, self.speaker, tidy(&text, &ear.names))); }
            self.open.clear(); self.fresh = 0;
        }
    }
    /// The words so far of someone still talking, when at least a second is new.
    pub fn partial(&mut self, ear: &Ear) -> Option<String> {
        if self.fresh < RATE { return None; }
        self.fresh = 0;
        Some(ear.read(&self.open).text).filter(|t| !t.is_empty())
    }
    pub fn finish(&mut self, ear: &Ear, offset: f64, out: &mut dyn FnMut(Line)) { unsafe { nw_vad_flush(self.vad) }; self.take(ear, offset, out); }
}
impl Drop for Lane { fn drop(&mut self) { unsafe { nw_vad_free(self.vad) } } }

pub struct Imported { pub lines: Vec<Line>, pub duration: f64, pub levels: Vec<f32> }
/// Transcribes a finished recording from disk.
pub fn transcribe(file: &Path, speaker: Speaker, ear: &Ear, cancel: &notewake_kit::engines::Cancel, progress: &dyn Fn(f64)) -> Result<Imported, Fail> {
    use symphonia::core::{audio::SampleBuffer, codecs::DecoderOptions, errors::Error, formats::FormatOptions, io::MediaSourceStream, meta::MetadataOptions, probe::Hint};
    let bad = |e: Error| Fail::say(format!("That file could not be read: {e}"));
    let f = std::fs::File::open(file).map_err(|e| Fail::say(e.to_string()))?;
    let mut hint = Hint::new(); if let Some(e) = file.extension().and_then(|e| e.to_str()) { hint.with_extension(e); }
    let mut format = symphonia::default::get_probe().format(&hint, MediaSourceStream::new(Box::new(f), Default::default()), &FormatOptions::default(), &MetadataOptions::default()).map_err(bad)?.format;
    let track = format.tracks().iter().find(|t| t.codec_params.sample_rate.is_some()).ok_or_else(|| Fail::say("There is no sound in that file."))?;
    let (id, frames) = (track.id, track.codec_params.n_frames.unwrap_or(0));
    let mut decoder = symphonia::default::get_codecs().make(&track.codec_params, &DecoderOptions::default()).map_err(bad)?;
    let (mut lane, mut lines, mut levels, mut second) = (Lane::new(speaker, ear)?, vec![], vec![], Vec::<f32>::new());
    let (mut shape, mut done) = (None, 0u64);
    loop {
        if cancel.load(std::sync::atomic::Ordering::SeqCst) { return Err(Fail::Cancelled); }
        let packet = match format.next_packet() { Ok(p) if p.track_id() == id => p, Ok(_) => continue, Err(_) => break };
        let sound = match decoder.decode(&packet) { Ok(d) => d, Err(Error::DecodeError(_)) => continue, Err(_) => break };
        let spec = *sound.spec(); let n = sound.frames(); done += n as u64;
        let mut buf = SampleBuffer::<f32>::new(sound.capacity() as u64, spec); buf.copy_interleaved_ref(sound);
        let r = shape.get_or_insert_with(|| notewake_kit::lane::Resampler::new(spec.rate, spec.channels.count() as u16));
        let mono = r.push(buf.samples());
        lane.hear(&mono, ear, 0.0, &mut |l| lines.push(l));
        second.extend(&mono);
        while second.len() >= RATE { levels.push(loudness(&second[..RATE])); second.drain(..RATE); }
        if frames > 0 { progress(done as f64 / frames as f64); }
    }
    lane.finish(ear, 0.0, &mut |l| lines.push(l));
    if !second.is_empty() { levels.push(loudness(&second)); }
    Ok(Imported { lines, duration: lane.fed as f64 / RATE as f64, levels })
}
