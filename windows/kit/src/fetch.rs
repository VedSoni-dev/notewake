//! Speech models: what they are, how big, and a download that is checked before it is used. Nothing is fetched until the person says so.
use crate::engines::{quiet, Cancel, Fail};
use sha2::{Digest, Sha256};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::atomic::Ordering;
use std::time::Duration;

pub struct Part { pub name: &'static str, pub url: &'static str, pub size: u64, pub sha256: &'static str }
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Family { Parakeet, Whisper }
pub struct Model { pub id: &'static str, pub label: &'static str, pub detail: &'static str, pub family: Family, pub languages: &'static [&'static str], pub parts: &'static [Part] }
impl Model {
    pub fn size(&self) -> u64 { self.parts.iter().map(|p| p.size).sum() }
    pub fn file(&self, root: &Path, ending: &str) -> PathBuf { root.join(self.id).join(self.parts.iter().find(|p| p.name.ends_with(ending)).map(|p| p.name).unwrap_or(ending)) }
    /// Every part is there at its full size. Checksums are read once, at download.
    pub fn ready(&self, root: &Path) -> bool { self.parts.iter().all(|p| std::fs::metadata(root.join(self.id).join(p.name)).is_ok_and(|m| m.len() == p.size)) }
}
pub fn model(id: &str) -> &'static Model { MODELS.iter().find(|m| m.id == id).unwrap_or(&MODELS[0]) }

const VAD: Part = Part { name: "silero_vad.onnx", url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx", size: 643_854, sha256: "9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6" };
macro_rules! hf { ($repo:literal, $rev:literal, $file:literal, $size:literal, $sha:literal) => {
    Part { name: $file, url: concat!("https://huggingface.co/csukuangfj/", $repo, "/resolve/", $rev, "/", $file), size: $size, sha256: $sha } } }

/// Pinned to one revision each, so a changed file upstream fails the check instead of being used.
pub const MODELS: &[Model] = &[
    Model { id: "parakeet-v3", label: "Parakeet", detail: "The most accurate. English, Spanish, French, German, Italian, Portuguese and 19 more European languages. By NVIDIA, CC BY 4.0.", family: Family::Parakeet,
        languages: &["en", "es", "fr", "de", "it", "pt", "nl", "pl", "ru", "uk", "sv", "da", "fi", "cs", "el", "hu", "ro"], parts: &[
        hf!("sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8", "1b9656b62082e659d631466eedad15e7fa75b2e0", "encoder.int8.onnx", 653_312_901, "75746d7d8c3c386eb12e4a853f97bc821c577f2635aba078777ed3466c5dfd2f"),
        hf!("sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8", "1b9656b62082e659d631466eedad15e7fa75b2e0", "decoder.int8.onnx", 11_845_274, "0222a86147299d4dee90edf95b6d13827edb42ad8b7c9cf0b2582f030937c0b5"),
        hf!("sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8", "1b9656b62082e659d631466eedad15e7fa75b2e0", "joiner.int8.onnx", 6_355_277, "cbd02f3696e9944970111fb439d9c3fd365a80374565f13f2b9c7007d253fc98"),
        hf!("sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8", "1b9656b62082e659d631466eedad15e7fa75b2e0", "tokens.txt", 93_939, "d58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d"), VAD] },
    Model { id: "whisper-base-en", label: "Whisper base", detail: "Small and light, for older PCs. English only, and it mishears more. By OpenAI, MIT.", family: Family::Whisper, languages: &["en"], parts: &[
        hf!("sherpa-onnx-whisper-base.en", "59eea950fc76df2453efb57e6c0fd334548e8ffe", "base.en-encoder.int8.onnx", 29_120_534, "ef6b936f4c9b1d90a3b68634b60c4ed8576b26172b33c2535ec0e933c9edb823"),
        hf!("sherpa-onnx-whisper-base.en", "59eea950fc76df2453efb57e6c0fd334548e8ffe", "base.en-decoder.int8.onnx", 130_669_978, "f7162ad6db2dbef16cfaeaa7f945b9d7dd9c1b8d472f6aca82f2273d185e4d41"),
        hf!("sherpa-onnx-whisper-base.en", "59eea950fc76df2453efb57e6c0fd334548e8ffe", "base.en-tokens.txt", 835_554, "306cd27f03c1a714eca7108e03d66b7dc042abe8c258b44c199a7ed9838dd930"), VAD] },
    Model { id: "whisper-small", label: "Whisper small", detail: "For Hindi, Japanese, Korean, Chinese and most other languages. Slower. By OpenAI, MIT.", family: Family::Whisper,
        languages: &["hi", "ja", "ko", "zh", "en", "es", "fr", "de", "it", "pt", "ar", "tr", "nl", "pl", "ru", "uk", "sv", "da", "fi", "cs", "el", "hu", "ro"], parts: &[
        hf!("sherpa-onnx-whisper-small", "8f3c18b358db4d1f2fc1eae49d75cd20989e4309", "small-encoder.int8.onnx", 112_442_483, "4cbe7b22fa9026b843b60a68640c747de05bafb1a11b57edc0e66c232d9f33a9"),
        hf!("sherpa-onnx-whisper-small", "8f3c18b358db4d1f2fc1eae49d75cd20989e4309", "small-decoder.int8.onnx", 262_226_114, "acad50b5c782696e91b55914cc5ab4f756f1532f76e22aa6fc615f39fb69a8ee"),
        hf!("sherpa-onnx-whisper-small", "8f3c18b358db4d1f2fc1eae49d75cd20989e4309", "small-tokens.txt", 816_730, "b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126"), VAD] },
];

pub fn sha256(path: &Path) -> std::io::Result<String> {
    let (mut f, mut h, mut buf) = (std::fs::File::open(path)?, Sha256::new(), vec![0u8; 1 << 20]);
    loop { let n = f.read(&mut buf)?; if n == 0 { break; } h.update(&buf[..n]); }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

/// Downloads what is missing. `progress` gets bytes done so far. A stopped download carries on where it was.
pub fn download(m: &Model, root: &Path, cancel: &Cancel, progress: &dyn Fn(u64)) -> Result<(), Fail> {
    let dir = root.join(m.id);
    std::fs::create_dir_all(&dir).map_err(|e| Fail::say(format!("Could not make a folder for the speech model: {e}")))?;
    let mut before = 0;
    for p in m.parts { fetch(p, &dir, cancel, &|n| progress(before + n))?; before += p.size; progress(before); }
    Ok(())
}
pub fn fetch(p: &Part, dir: &Path, cancel: &Cancel, progress: &dyn Fn(u64)) -> Result<(), Fail> {
    let (done, part) = (dir.join(p.name), dir.join(format!("{}.part", p.name)));
    let size = |f: &Path| std::fs::metadata(f).map(|m| m.len()).unwrap_or(0);
    if size(&done) == p.size { return Ok(()); }
    if size(&part) > p.size { let _ = std::fs::remove_file(&part); }
    if size(&part) < p.size {
        let mut c = quiet("curl");
        c.args(["-sSfL", "--retry", "3", "--connect-timeout", "20", "--speed-limit", "1000", "--speed-time", "60", "-C", "-", "-o"]).arg(&part).arg(p.url).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::piped());
        let mut child = c.spawn().map_err(|e| Fail::say(format!("Could not start the download: {e}")))?;
        let status = loop {
            if let Some(s) = child.try_wait().map_err(|e| Fail::say(e.to_string()))? { break s; }
            if cancel.load(Ordering::SeqCst) { let _ = child.kill(); let _ = child.wait(); return Err(Fail::Cancelled); }
            progress(size(&part)); std::thread::sleep(Duration::from_millis(200));
        };
        if !status.success() {
            let mut why = String::new(); if let Some(mut e) = child.stderr.take() { let _ = e.read_to_string(&mut why); }
            return Err(Fail::say(format!("The speech model did not download. {}", why.trim())));
        }
    }
    if size(&part) != p.size || sha256(&part).map_err(|e| Fail::say(e.to_string()))? != p.sha256 {
        let _ = std::fs::remove_file(&part);
        return Err(Fail::say(format!("{} did not match its checksum, so Notewake deleted it. Try the download again.", p.name)));
    }
    std::fs::rename(&part, &done).map_err(|e| Fail::say(e.to_string()))
}
