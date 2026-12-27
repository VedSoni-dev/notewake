use chrono::{DateTime, Local, SubsecRound, Utc};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashSet};

/// Ids are written in capitals, the way the Mac app writes them.
pub fn new_id() -> String { uuid::Uuid::new_v4().to_string().to_uppercase() }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Speaker { You, Them }
impl Speaker { pub fn label(self) -> &'static str { if self == Speaker::You { "You" } else { "Them" } } }

/// One finished stretch of speech. `start` is seconds from the beginning of the recording.
/// Fields are in alphabetical order in every type here, so files match the Mac app's sorted keys.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Line { pub id: String, pub speaker: Speaker, pub start: f64, pub text: String }
impl Line {
    /// "Them: hello", or "Ana: hello" when a pasted transcript said who it was.
    pub fn spoken(&self) -> String {
        static R: std::sync::OnceLock<regex::Regex> = std::sync::OnceLock::new();
        let named = self.speaker == Speaker::Them && R.get_or_init(|| regex::Regex::new(r"^\p{L}[\p{L}\p{M}'’. \-]{0,39}: ").unwrap()).is_match(&self.text);
        if named { self.text.clone() } else { format!("{}: {}", self.speaker.label(), self.text) }
    }
    pub fn new(start: f64, speaker: Speaker, text: impl Into<String>) -> Self { Line { id: new_id(), speaker, start, text: text.into() } }
    /// The same words picked up by the other lane a moment apart. Short replies ("I will.") are never judged: too little to go on.
    pub fn echoes(&self, o: &Line) -> bool {
        fn bag(s: &str) -> HashSet<String> { s.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).map(String::from).collect() }
        let (a, b) = (bag(&self.text), bag(&o.text));
        if self.speaker == o.speaker || (self.start - o.start).abs() >= 8.0 || a.len().min(b.len()) < 4 { return false; }
        a.intersection(&b).count() as f64 / a.len().max(b.len()) as f64 > 0.65
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind { Heading, Point, Task }

/// One row of finished notes. `mine` rows are the person's own words, never rewritten.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Block {
    #[serde(default, skip_serializing_if = "Option::is_none")] pub at: Option<f64>,
    pub done: bool,
    pub id: String,
    pub kind: Kind,
    pub mine: bool,
    pub text: String,
}
impl Block {
    pub fn new(kind: Kind, text: impl Into<String>, at: Option<f64>) -> Self { Block { at, done: false, id: new_id(), kind, mine: false, text: text.into() } }
    pub fn own(text: impl Into<String>, at: Option<f64>) -> Self { Block { mine: true, ..Block::new(Kind::Point, text, at) } }
}

/// Swift's .iso8601 reads whole seconds only, so that is all that is ever written.
mod whole_seconds {
    use super::*;
    pub fn serialize<S: serde::Serializer>(d: &DateTime<Utc>, s: S) -> Result<S::Ok, S::Error> { s.serialize_str(&iso(d)) }
    pub fn deserialize<'a, D: serde::Deserializer<'a>>(d: D) -> Result<DateTime<Utc>, D::Error> {
        let s = String::deserialize(d)?;
        DateTime::parse_from_rfc3339(&s).map(|t| t.with_timezone(&Utc)).map_err(serde::de::Error::custom)
    }
}
pub fn iso(d: &DateTime<Utc>) -> String { d.format("%Y-%m-%dT%H:%M:%SZ").to_string() }

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Meeting {
    pub blocks: Vec<Block>,
    /// What to know before walking in.
    #[serde(default, skip_serializing_if = "Option::is_none")] pub brief: Option<String>,
    #[serde(with = "whole_seconds")] pub created: DateTime<Utc>,
    pub duration: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")] pub folder: Option<String>,
    pub id: String,
    /// Loudness, one value a second, 0...1. Drawn as the ribbon above the page.
    pub levels: Vec<f32>,
    pub lines: Vec<Line>,
    pub notes: String,
    /// Who was there: "Name <email>", an email or a name.
    #[serde(default, skip_serializing_if = "Option::is_none")] pub people: Option<Vec<String>>,
    /// When each typed line was started, keyed by the line's text.
    pub stamps: BTreeMap<String, f64>,
    pub title: String,
    #[serde(default, skip_serializing_if = "Option::is_none")] pub written_by: Option<String>,
}
impl Default for Meeting { fn default() -> Self { Meeting::new("") } }
impl Meeting {
    pub fn new(title: &str) -> Self {
        Meeting { blocks: vec![], brief: None, people: None, created: Utc::now().trunc_subsecs(0), duration: 0.0, folder: None, id: new_id(), levels: vec![], lines: vec![],
            notes: String::new(), stamps: BTreeMap::new(), title: title.into(), written_by: None }
    }
    pub fn display_title(&self) -> &str { if self.title.trim().is_empty() { "Untitled meeting" } else { &self.title } }
    pub fn sorted_lines(&self) -> Vec<&Line> { let mut l: Vec<&Line> = self.lines.iter().collect(); l.sort_by(|a, b| a.start.total_cmp(&b.start)); l }
    pub fn transcript(&self) -> String {
        self.sorted_lines().iter().map(|l| format!("[{}] {}", clock(l.start), l.spoken())).collect::<Vec<_>>().join("\n")
    }
    /// The last moment anything is known about.
    pub fn end(&self) -> f64 { self.lines.iter().map(|l| l.start).fold(self.duration, f64::max) }

    pub fn markdown(&self) -> String {
        let when = self.created.with_timezone(&Local).format("%B %-d, %Y at %-I:%M %p").to_string();
        let mut out = vec![format!("# {}", self.display_title()), String::new(), when, String::new()];
        if self.blocks.is_empty() { if !self.notes.is_empty() { out.push(self.notes.clone()); } }
        for b in &self.blocks {
            match b.kind {
                Kind::Heading => { out.push(String::new()); out.push(format!("## {}", b.text)); }
                Kind::Point => out.push(format!("- {}", b.text)),
                Kind::Task => out.push(format!("- [{}] {}", if b.done { "x" } else { " " }, b.text)),
            }
        }
        out.join("\n")
    }

    /// Keeps the time a line was started while its text is being edited.
    pub fn edit_notes(&mut self, new: &str, now: Option<f64>) {
        let new = new.replace("\r\n", "\n");
        let old: Vec<String> = self.notes.split('\n').map(key).collect();
        let fresh: Vec<String> = new.split('\n').map(key).collect();
        let mut kept = BTreeMap::new();
        for (i, k) in fresh.iter().enumerate().filter(|(_, k)| !k.is_empty()) {
            let before = if old.len() == fresh.len() { self.stamps.get(&old[i]) } else { None };
            if let Some(s) = self.stamps.get(k).or(before).copied().or(now) { kept.insert(k.clone(), s); }
        }
        self.notes = new; self.stamps = kept;
    }
    /// The person's own non-empty lines, bullets stripped, in order.
    pub fn typed_lines(&self) -> Vec<String> { self.notes.split('\n').map(key).filter(|k| !k.is_empty()).collect() }
}
pub fn key(s: &str) -> String { s.trim_matches(|c| " \t\r-*•#>".contains(c)).to_string() }

pub fn clock(s: f64) -> String {
    let t = s.max(0.0) as u64; let h = t / 3600;
    if h > 0 { format!("{h}:{:02}:{:02}", t / 60 % 60, t % 60) } else { format!("{}:{:02}", t / 60, t % 60) }
}
pub fn seconds(s: &str) -> Option<f64> {
    let p: Vec<f64> = s.split(':').map(|x| x.trim().parse().ok()).collect::<Option<_>>()?;
    if (2..=3).contains(&p.len()) { Some(p.iter().fold(0.0, |a, b| a * 60.0 + b)) } else { None }
}
