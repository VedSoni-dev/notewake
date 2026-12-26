use crate::library::Library;
use crate::models::*;
use std::collections::HashMap;
use std::time::{Duration, Instant, SystemTime};

/// The meetings as the window sees them. Edits are saved a moment later; files changed by the MCP server are picked up.
#[derive(Default)]
pub struct Store { pub library: Library, pub meetings: Vec<Meeting>, pub recording: Option<String>, unsaved: HashMap<String, Instant>, seen: Option<SystemTime> }

impl Store {
    pub fn new(library: Library) -> Self { let _ = library.prepare(); let mut s = Store { library, ..Default::default() }; s.reload(); s }
    /// True when the folder changed since the last look.
    pub fn reload(&mut self) -> bool {
        let stamp = std::fs::metadata(self.library.folder()).and_then(|m| m.modified()).ok();
        if stamp == self.seen { return false; }
        self.seen = stamp;
        let mut fresh = self.library.all();
        for m in self.meetings.drain(..) { // what is being typed or recorded here wins over the file
            if self.unsaved.contains_key(&m.id) || self.recording.as_ref() == Some(&m.id) {
                match fresh.iter_mut().find(|f| f.id == m.id) { Some(f) => *f = m, None => fresh.push(m) }
            }
        }
        fresh.sort_by(|a, b| b.created.cmp(&a.created));
        self.meetings = fresh;
        true
    }
    pub fn get(&self, id: &str) -> Option<&Meeting> { self.meetings.iter().find(|m| m.id == id) }
    pub fn edit(&mut self, id: &str, change: impl FnOnce(&mut Meeting)) -> bool {
        let Some(m) = self.meetings.iter_mut().find(|m| m.id == id) else { return false };
        change(m); self.unsaved.insert(id.into(), Instant::now()); true
    }
    pub fn flush(&mut self, id: &str) -> Result<(), String> {
        self.unsaved.remove(id);
        let Some(m) = self.get(id) else { return Ok(()) };
        self.library.save(m).map_err(|e| format!("Could not save: {e}"))
    }
    /// Saves edits that have rested for `rest`.
    pub fn flush_rested(&mut self, rest: Duration) -> Result<(), String> {
        let due: Vec<String> = self.unsaved.iter().filter(|(_, t)| t.elapsed() >= rest).map(|(id, _)| id.clone()).collect();
        due.iter().try_for_each(|id| self.flush(id))
    }
    pub fn create(&mut self, title: &str) -> Result<String, String> {
        let m = Meeting::new(title); let id = m.id.clone();
        self.meetings.insert(0, m); self.flush(&id)?; Ok(id)
    }
    /// `bin` moves the file to the Recycle Bin.
    pub fn delete(&mut self, id: &str, bin: impl FnOnce(&std::path::Path) -> Result<(), String>) -> Result<(), String> {
        if self.recording.as_deref() == Some(id) { return Err("Stop recording first.".into()); }
        let file = self.library.file(id).ok_or("No meeting has that id.")?;
        self.unsaved.remove(id); bin(&file)?;
        self.meetings.retain(|m| m.id != id); Ok(())
    }
    /// On speakers the microphone also hears the other side: keep only the clean copy.
    pub fn heard(&mut self, id: &str, new: Line) -> bool {
        let Some(m) = self.get(id) else { return false };
        if new.speaker == Speaker::You && m.lines.iter().any(|l| l.echoes(&new)) { return false; }
        self.edit(id, |m| {
            if new.speaker == Speaker::Them { m.lines.retain(|l| !l.echoes(&new)); }
            m.lines.push(new); m.lines.sort_by(|a, b| a.start.total_cmp(&b.start));
        })
    }
    pub fn folders(&self) -> Vec<String> { let mut f: Vec<String> = self.meetings.iter().filter_map(|m| m.folder.clone()).collect(); f.sort(); f.dedup(); f }
}
