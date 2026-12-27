use crate::models::*;
use std::collections::HashSet;
use std::io;
use std::path::PathBuf;
use unicode_normalization::UnicodeNormalization;

/// Every meeting is one JSON file in %APPDATA%\Notewake\meetings, in the Mac app's format. The app and the MCP server share it.
#[derive(Clone)]
pub struct Library { pub root: PathBuf }
pub struct Hit<'a> { pub meeting: &'a Meeting, pub score: f64, pub excerpts: Vec<&'a Line> }

impl Default for Library { fn default() -> Self { Library::new(None) } }
impl Library {
    pub fn new(root: Option<PathBuf>) -> Self {
        let env = |n: &str| std::env::var_os(n).filter(|v| !v.is_empty()).map(PathBuf::from);
        let root = root.or_else(|| env("NOTEWAKE_HOME")).unwrap_or_else(|| {
            // Off Windows this only runs for development, so it stays clear of the Mac app's own meetings.
            if cfg!(windows) { env("APPDATA").unwrap_or_default().join("Notewake") } else { env("HOME").unwrap_or_default().join(".notewake-windows-dev") }
        });
        Library { root }
    }
    pub fn folder(&self) -> PathBuf { self.root.join("meetings") }
    /// None when the id is not a UUID, so an id can never name another path.
    pub fn file(&self, id: &str) -> Option<PathBuf> { uuid::Uuid::parse_str(id).ok().map(|u| self.folder().join(format!("{}.json", u.to_string().to_uppercase()))) }
    pub fn prepare(&self) -> io::Result<()> { std::fs::create_dir_all(self.folder()) }

    pub fn save(&self, m: &Meeting) -> io::Result<()> {
        self.prepare()?;
        let file = self.file(&m.id).ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "bad meeting id"))?;
        // Written beside and renamed, so a crash never leaves half a meeting.
        let part = file.with_extension(format!("{}.tmp", std::process::id()));
        std::fs::write(&part, serde_json::to_vec(m)?)?;
        let mut result = std::fs::rename(&part, &file);
        for _ in 0..5 { // antivirus or the other process can hold the file for a moment on Windows
            if result.is_ok() { break; }
            std::thread::sleep(std::time::Duration::from_millis(40)); result = std::fs::rename(&part, &file);
        }
        if result.is_err() { let _ = std::fs::remove_file(&part); }
        result
    }
    pub fn load(&self, id: &str) -> Option<Meeting> { serde_json::from_slice(&std::fs::read(self.file(id)?).ok()?).ok() }
    pub fn all(&self) -> Vec<Meeting> {
        let mut out: Vec<Meeting> = std::fs::read_dir(self.folder()).into_iter().flatten().flatten().map(|f| f.path())
            .filter(|p| p.extension().is_some_and(|e| e == "json"))
            .filter_map(|p| serde_json::from_slice(&std::fs::read(p).ok()?).ok()).collect();
        out.sort_by(|a, b| b.created.cmp(&a.created));
        out
    }
}

const STOP: [&str; 33] = ["the", "and", "for", "that", "this", "with", "was", "were", "are", "did", "does", "what", "when", "who", "how",
    "we", "you", "it", "is", "to", "of", "in", "on", "at", "an", "about", "say", "said", "my", "our", "me", "do", "be"];

pub fn words(s: &str) -> Vec<String> {
    let plain: String = s.to_lowercase().nfd().filter(|c| !('\u{300}'..='\u{36f}').contains(c)).nfc().collect();
    plain.split(|c: char| !c.is_alphanumeric())
        .filter(|w| (w.chars().count() > 1 || w.chars().next().is_some_and(char::is_numeric)) && !STOP.contains(w)).map(String::from).collect()
}
pub fn bag(s: &str) -> HashSet<String> { words(s).into_iter().collect() }

pub fn rank<'a>(query: &str, meetings: &'a [Meeting], limit: usize) -> Vec<Hit<'a>> {
    let q = bag(query);
    if q.is_empty() { return vec![]; }
    let long = |s: &String| s.chars().count() > 3;
    let hits = |s: &str| -> f64 {
        let w = bag(s);
        q.iter().filter(|t| w.contains(*t) || w.iter().any(|x| long(x) && long(t) && (x.starts_with(t.as_str()) || t.starts_with(x.as_str())))).count() as f64
    };
    let mut out: Vec<Hit> = meetings.iter().filter_map(|m| {
        let mut scored: Vec<(&Line, f64)> = m.lines.iter().map(|l| (l, hits(&l.text))).filter(|x| x.1 > 0.0).collect();
        scored.sort_by(|a, b| b.1.total_cmp(&a.1).then(a.0.start.total_cmp(&b.0.start)));
        let score = hits(&m.title) * 4.0 + hits(&m.notes) * 3.0 + hits(&m.people.iter().flatten().cloned().collect::<Vec<_>>().join(" ")) * 3.0 + m.blocks.iter().map(|b| hits(&b.text)).sum::<f64>() * 1.5 + scored.iter().take(8).map(|x| x.1).sum::<f64>();
        (score > 0.0).then(|| Hit { meeting: m, score, excerpts: scored.iter().take(5).map(|x| x.0).collect() })
    }).collect();
    out.sort_by(|a, b| b.score.total_cmp(&a.score));
    out.truncate(limit);
    out
}
