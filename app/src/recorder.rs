//! The microphone and everything the PC is playing, each in its own lane. Sound lives in memory until it is read, then it is gone.
use crate::ear::{Ear, Lane};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{ErrorKind, SampleFormat};
use notewake_kit::fetch::Model;
use notewake_kit::lane::{loudness, Clock, Resampler, RATE};
use notewake_kit::{Fail, Line, Speaker};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{mpsc, Arc};
use std::time::{Duration, Instant};

enum Msg { Sound(usize, Instant, Vec<f32>), Lost(usize) }
pub enum Said { Line(Line), Partial(Speaker, Option<String>), Broken(String) }

pub struct Recorder { stop: Arc<AtomicBool>, peak: Arc<AtomicU32>, thread: Option<std::thread::JoinHandle<()>>, pub warnings: Vec<String> }
pub struct Setup { pub model: &'static Model, pub models: PathBuf, pub language: String, pub offset: f64, pub microphone: String, pub names: Vec<String> }

pub fn microphones() -> Vec<(String, String)> {
    let Ok(list) = cpal::default_host().input_devices() else { return vec![] };
    list.filter_map(|d| Some((d.id().ok()?.to_string(), d.description().ok()?.name().to_string()))).collect()
}

fn explain(who: Speaker, e: &cpal::Error) -> String {
    match (who, e.kind()) {
        (Speaker::You, ErrorKind::PermissionDenied) => "Windows is not letting Notewake use the microphone. In Settings, open Privacy & security, Microphone, and turn on \"Let desktop apps access your microphone\".".into(),
        (Speaker::You, _) => format!("The microphone did not start: {e}"),
        (Speaker::Them, _) => format!("The PC's sound could not be heard: {e}"),
    }
}

/// Opens one side. Reading from an output device is what turns on WASAPI loopback.
fn open(who: Speaker, wanted: &str, lane: usize, to: mpsc::Sender<Msg>, peak: Arc<AtomicU32>) -> Result<(cpal::Stream, Option<String>), String> {
    let host = cpal::default_host(); let mut note = None;
    let device = if who == Speaker::Them { host.default_output_device().ok_or("No speakers or headphones are connected, so only your microphone is recorded.")? } else {
        let picked = if wanted.is_empty() { None } else { host.input_devices().ok().and_then(|mut l| l.find(|d| d.id().is_ok_and(|i| i.to_string() == wanted))) };
        if picked.is_none() && !wanted.is_empty() { note = Some("The microphone you picked is not connected. Using the PC's default.".to_string()); }
        picked.or_else(|| host.default_input_device()).ok_or("No microphone is connected. Recording the PC's sound only.")?
    };
    let config = if who == Speaker::Them { device.default_output_config() } else { device.default_input_config() }.map_err(|e| explain(who, &e))?;
    let (rate, channels, format) = (config.sample_rate(), config.channels(), config.sample_format());
    let mut shape = Resampler::new(rate, channels); let mut window: Vec<f32> = vec![]; let lost = to.clone();
    let data = move |d: &cpal::Data, _: &cpal::InputCallbackInfo| {
        let sound: Vec<f32> = match format {
            SampleFormat::F32 => d.as_slice::<f32>().map(<[f32]>::to_vec),
            SampleFormat::I16 => d.as_slice::<i16>().map(|s| s.iter().map(|x| *x as f32 / 32_768.0).collect()),
            SampleFormat::I32 => d.as_slice::<i32>().map(|s| s.iter().map(|x| *x as f32 / 2_147_483_648.0).collect()),
            _ => None,
        }.unwrap_or_default();
        let mono = shape.push(&sound);
        window.extend(&mono);
        if window.len() >= RATE / 12 { peak.fetch_max(loudness(&window).to_bits(), Ordering::Relaxed); window.clear(); }
        let _ = to.send(Msg::Sound(lane, Instant::now(), mono));
    };
    if !matches!(format, SampleFormat::F32 | SampleFormat::I16 | SampleFormat::I32) { return Err(format!("{}'s sound format ({format}) is not supported.", who.label())); }
    let failed = move |e: cpal::Error| if matches!(e.kind(), ErrorKind::DeviceNotAvailable | ErrorKind::StreamInvalidated | ErrorKind::HostUnavailable) { let _ = lost.send(Msg::Lost(lane)); };
    let s = device.build_input_stream_raw(config.into(), format, data, failed, Some(Duration::from_secs(5))).map_err(|e| explain(who, &e))?;
    s.play().map_err(|e| explain(who, &e))?;
    Ok((s, note))
}

impl Recorder {
    pub fn start(setup: Setup, tell: impl Fn(Said) + Send + 'static) -> Result<Recorder, Fail> {
        let (stop, peak) = (Arc::new(AtomicBool::new(false)), Arc::new(AtomicU32::new(0)));
        let (ready, opened) = mpsc::channel();
        let (stopped, level) = (stop.clone(), peak.clone());
        let thread = std::thread::Builder::new().name("recorder".into()).spawn(move || work(setup, stopped, level, ready, tell)).map_err(|e| Fail::say(e.to_string()))?;
        match opened.recv() {
            Ok(Ok(warnings)) => Ok(Recorder { stop, peak, thread: Some(thread), warnings }),
            Ok(Err(e)) => Err(Fail::say(e)),
            Err(_) => Err(Fail::say("The recorder stopped before it started.")),
        }
    }
    /// Loudest moment since the last call, 0...1.
    pub fn level(&self) -> f32 { f32::from_bits(self.peak.swap(0, Ordering::Relaxed)) }
    /// Stops listening, reads what is left, then returns.
    pub fn stop(mut self) { self.stop.store(true, Ordering::SeqCst); if let Some(t) = self.thread.take() { let _ = t.join(); } }
}

fn work(setup: Setup, stop: Arc<AtomicBool>, peak: Arc<AtomicU32>, ready: mpsc::Sender<Result<Vec<String>, String>>, tell: impl Fn(Said)) {
    const SIDES: [Speaker; 2] = [Speaker::Them, Speaker::You];
    let (to, from) = mpsc::channel(); let began = Instant::now();
    let mut warnings = vec![];
    let mut start = |i: usize| match open(SIDES[i], &setup.microphone, i, to.clone(), peak.clone()) { Ok((s, note)) => { warnings.extend(note); Some(s) } Err(e) => { warnings.push(e); None } };
    let mut streams = [start(0), start(1)];
    if streams.iter().all(Option::is_none) { let _ = ready.send(Err(warnings.join("\n"))); return; }
    let used = [streams[0].is_some(), streams[1].is_some()];
    let _ = ready.send(Ok(warnings));
    let _awake = Awake::new();
    // Listening has begun; what is said while the model loads waits in the queue.
    let made = Ear::open(setup.model, &setup.models, &setup.language, setup.names.clone()).and_then(|e| Ok((Lane::new(SIDES[0], &e)?, Lane::new(SIDES[1], &e)?, e)));
    let (a, b, ear) = match made { Ok(x) => x, Err(e) => { tell(Said::Broken(e.to_string())); return; } };
    let mut lanes = [a, b]; let mut clocks = [Clock::default(), Clock::default()];
    let mut retry: [Option<Instant>; 2] = [None, None]; let mut slow = Duration::ZERO; let mut asked = Instant::now();
    let mut hear = |i: usize, at: Instant, sound: &[f32], lanes: &mut [Lane; 2]| {
        let c = &mut clocks[i]; let gap = c.gap(at.duration_since(began).as_secs_f64(), sound.len());
        let mut line = |l: Line| { tell(Said::Partial(l.speaker, None)); tell(Said::Line(l)); };
        for part in [&vec![0.0; gap][..], sound] { if !part.is_empty() { lanes[i].hear(part, &ear, setup.offset, &mut line); c.fed += part.len() as u64; } }
    };
    loop {
        match from.recv_timeout(Duration::from_millis(100)) {
            Ok(Msg::Sound(i, at, s)) => { hear(i, at, &s, &mut lanes); if !stop.load(Ordering::SeqCst) && asked.elapsed() < Duration::from_millis(1200) { continue; } }
            Ok(Msg::Lost(i)) => { streams[i] = None; if retry[i].is_none() { retry[i] = Some(Instant::now()); } }
            Err(_) => for i in 0..2 { if used[i] { hear(i, Instant::now(), &[], &mut lanes); } }, // the queue is empty: keep quiet lanes on time, so a last sentence is closed
        }
        if stop.load(Ordering::SeqCst) { break; }
        for i in 0..2 {
            // Headphones plugged in or taken out: carry on with whatever Windows now uses.
            if retry[i].is_some_and(|t| Instant::now() >= t) {
                match open(SIDES[i], &setup.microphone, i, to.clone(), peak.clone()) { Ok((s, _)) => { streams[i] = Some(s); retry[i] = None; } Err(_) => retry[i] = Some(Instant::now() + Duration::from_secs(1)) }
            }
        }
        // Words still being spoken, only while the PC keeps up.
        if asked.elapsed() >= Duration::from_millis(1200).max(slow * 4) {
            asked = Instant::now();
            for l in lanes.iter_mut() { let t = Instant::now(); if let Some(p) = l.partial(&ear) { slow = t.elapsed(); tell(Said::Partial(l.speaker, Some(p))); } }
        }
    }
    streams = [None, None]; drop(streams);
    while let Ok(m) = from.try_recv() { if let Msg::Sound(i, at, s) = m { hear(i, at, &s, &mut lanes); } }
    for l in lanes.iter_mut() { l.finish(&ear, setup.offset, &mut |x| tell(Said::Line(x))); }
}

/// Keeps Windows from sleeping in the middle of a meeting nobody is typing in.
struct Awake;
impl Awake { fn new() -> Self { #[cfg(windows)] unsafe { use windows_sys::Win32::System::Power::*; SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED); } Awake } }
impl Drop for Awake { fn drop(&mut self) { #[cfg(windows)] unsafe { use windows_sys::Win32::System::Power::*; SetThreadExecutionState(ES_CONTINUOUS); } } }
