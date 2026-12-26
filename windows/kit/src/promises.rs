//! What people said they would do, and where a plan moved to. Plain rules, so they hold whichever model writes the notes.
use crate::library::{bag, words};
use crate::models::{clock, seconds};
use crate::writer::stamp;
use regex::Regex;
use std::sync::OnceLock;

#[derive(Clone, Debug, PartialEq)]
pub struct Promise { pub time: String, pub owner: String, pub action: String }
impl Promise { pub fn new(time: &str, owner: &str, action: &str) -> Self { Promise { time: time.into(), owner: owner.into(), action: action.into() } } }

pub const TURNS: [&str; 13] = ["actually", "wait", "instead", "move", "moves", "change", "changed", "rather", "scratch", "sorry", "cancel", "push", "reschedule"];
const DAYS: [&str; 7] = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"];
const CAN: [&str; 10] = ["send", "bring", "share", "write", "set", "book", "check", "call", "email", "review"];

fn regex(cell: &'static OnceLock<Regex>, s: &str) -> &'static Regex { cell.get_or_init(|| Regex::new(s).unwrap()) }

/// "[0:37] You: It stays here." gives 37, "You" and the words.
fn said(line: &str) -> Option<(f64, String, String)> {
    let (t, rest) = stamp(line);
    let (who, text) = rest.split_once(": ")?;
    Some((t?, who.to_string(), text.to_string()))
}

/// "[0:37] You: It stays here. I can send our security report tonight." gives You: send our security report tonight.
pub fn vows(transcript: &str) -> Vec<Promise> {
    static R: OnceLock<Regex> = OnceLock::new();
    let r = regex(&R, r"(?i)\bI(?:['’]ll| will| (can))\s+");
    let mut out = vec![];
    for line in transcript.split('\n') {
        let Some((t, owner, text)) = said(line).filter(|s| !s.2.ends_with('?')) else { continue };
        let mut from = 0;
        for c in r.captures_iter(&text) {
            let m = c.get(0).unwrap();
            if m.start() < from { continue; }
            let rest = &text[m.end()..];
            if c.get(1).is_some() && !CAN.iter().any(|v| rest.to_lowercase().starts_with(v)) { continue; }
            // A full stop ends the promise, but not the one inside "3.5".
            let end = rest.char_indices().find(|(i, ch)| *ch == ';' || (*ch == '.' && !rest[i + 1..].starts_with(|n: char| n.is_ascii_digit()))).map(|x| x.0).unwrap_or(rest.len());
            from = m.end() + end;
            let mut act = rest[..end].trim();
            for w in ["also ", "just ", "definitely "] { if act.get(..w.len()).is_some_and(|p| p.eq_ignore_ascii_case(w)) { act = &act[w.len()..]; } }
            let low = act.to_lowercase();
            if !(2..=22).contains(&act.split_whitespace().count()) || ["be ", "not ", "never ", "say ", "admit "].iter().any(|p| low.starts_with(p)) { continue; }
            out.push(Promise { time: clock(t), owner: owner.clone(), action: act.to_string() });
        }
    }
    out
}

fn overlap(a: &str, b: &str) -> f64 {
    let (a, b) = (bag(a), bag(b));
    if a.is_empty() || b.is_empty() { 0.0 } else { a.intersection(&b).count() as f64 / a.len().min(b.len()) as f64 }
}

/// Saying "I will" out loud always counts, whether or not the model noticed. The spoken version wins when it has the deadline.
pub fn merge(found: Vec<Promise>, vows: Vec<Promise>, transcript: &str) -> Vec<Promise> {
    let lines: Vec<(f64, String)> = transcript.split('\n').filter_map(said).map(|s| (s.0, s.1)).collect();
    let mut out = found;
    for p in out.iter_mut().filter(|p| ["i", "me", "we", "speaker", ""].contains(&p.owner.trim().to_lowercase().as_str())) {
        let Some(t) = seconds(&p.time) else { continue };
        if let Some(l) = lines.iter().min_by(|a, b| (a.0 - t).abs().total_cmp(&(b.0 - t).abs())) { p.owner = l.1.clone(); }
    }
    for v in vows {
        match out.iter().position(|p| overlap(&p.action, &v.action) >= 0.5) {
            Some(i) => if (dated(&v.action) && !dated(&out[i].action)) || v.action.chars().count() > out[i].action.chars().count() + 12 { out[i] = v; },
            None => out.push(v),
        }
    }
    out
}

/// To-do lines for spoken promises that `raw` (notes in Writer's format) does not have yet, with moved days already followed.
pub fn left_out(raw: &str, transcript: &str) -> String {
    let have: Vec<(Option<f64>, String)> = raw.split('\n').filter_map(|l| l.trim().strip_prefix('!').map(stamp))
        .map(|(t, r)| (t, r.split_once(": ").map(|x| x.1.to_string()).unwrap_or(r))).collect();
    let all = vows(transcript);
    all.iter().filter(|v| {
        let t = seconds(&v.time);
        let alone = all.iter().filter(|o| o.time == v.time).count() == 1;
        !have.iter().any(|(at, text)| overlap(text, &v.action) >= 0.5 || (alone && at.is_some() && *at == t))
    }).map(|v| {
        let from = seconds(&v.time).unwrap_or(0.0);
        let action = moved(&v.action, &after(transcript, from)).unwrap_or_else(|| v.action.clone());
        format!("! [{}] {}: {}\n", v.time, v.owner, action)
    }).collect()
}

/// The transcript lines after `from`, for three minutes.
pub fn after(transcript: &str, from: f64) -> Vec<String> {
    transcript.split('\n').filter(|l| stamp(l).0.is_some_and(|t| t >= from && t < from + 180.0)).skip(1).map(String::from).collect()
}
pub fn turns(s: &str) -> bool { words(s).iter().any(|w| TURNS.contains(&w.as_str())) }

/// "Wednesday at 10", then "Actually, wait, Wednesday is a holiday. Can we do Thursday?" becomes "Thursday at 10".
/// Only when the note's own day is named again beside a word of change and a different day follows.
pub fn moved(note: &str, later: &[String]) -> Option<String> {
    let low = note.to_lowercase();
    let day = DAYS.iter().find(|d| low.contains(*d))?;
    for (i, l) in later.iter().enumerate() {
        if !l.to_lowercase().contains(day) { continue; }
        let to = (i + 2).min(later.len() - 1);
        if !turns(&later[i.saturating_sub(1)..=to].join(" ")) { continue; }
        let after = later[i..=to].join(" ").to_lowercase();
        if let Some(new) = DAYS.iter().find(|d| *d != day && after.contains(*d)) {
            let new = format!("{}{}", new[..1].to_uppercase(), &new[1..]);
            return Some(Regex::new(&format!("(?i){day}")).unwrap().replace_all(note, new.as_str()).into_owned());
        }
    }
    None
}
pub fn dated(s: &str) -> bool {
    static R: OnceLock<Regex> = OnceLock::new();
    regex(&R, r"(?i)\b(mon|tues|wednes|thurs|fri|satur|sun)day\b|\btomorrow\b|\btonight\b|\bat \d|\b\d(st|nd|rd|th)\b").is_match(s)
}

/// Lines holding a number, or a name in mid-sentence, that the notes never mention.
pub fn missed(transcript: &str, notes: &str) -> Vec<String> {
    let have = bag(notes);
    transcript.split('\n').filter(|line| {
        let Some((_, text)) = line.split_once(": ") else { return false };
        let w: Vec<&str> = text.split_whitespace().map(|w| w.trim_matches(|c: char| !c.is_alphanumeric() && !"$€£+".contains(c))).filter(|w| !w.is_empty()).collect();
        if w.len() <= 4 { return false; }
        let keys: Vec<String> = w.iter().enumerate().filter(|(i, w)| w.chars().any(char::is_numeric)
            || (*i > 0 && w.chars().count() > 2 && w.starts_with(char::is_uppercase) && !w.contains(['\'', '’']))).flat_map(|(_, w)| words(w)).collect();
        !keys.is_empty() && !keys.iter().any(|k| have.contains(k))
    }).map(String::from).collect()
}
