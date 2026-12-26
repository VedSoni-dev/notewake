//! Timing and text rules for one voice lane, kept apart from the sound card so they can be tested.

pub const RATE: usize = 16_000;

/// Windows sends no loopback sound at all while nothing plays. Counting samples alone would then run slow,
/// so silence is put back wherever the clock is ahead of the samples.
#[derive(Default)]
pub struct Clock { pub fed: u64 }
impl Clock {
    /// Samples of silence to add before sound that arrived `at` seconds after the start and holds `n` samples.
    pub fn gap(&self, at: f64, n: usize) -> usize {
        let behind = (at * RATE as f64) as i64 - n as i64 - self.fed as i64;
        if behind > (RATE * 35 / 100) as i64 { behind as usize - RATE / 10 } else { 0 }
    }
}

/// Any number of channels at any rate, to one channel at 16 kHz.
pub struct Resampler { step: f64, pos: f64, tail: Vec<f32>, width: usize, channels: usize }
impl Resampler {
    pub fn new(rate: u32, channels: u16) -> Self {
        let step = rate as f64 / RATE as f64;
        Resampler { step, pos: 0.0, tail: vec![], width: step.ceil().max(1.0) as usize, channels: channels.max(1) as usize }
    }
    pub fn push(&mut self, sound: &[f32]) -> Vec<f32> {
        // Two overlapping averages over one output step are a cheap low-pass, enough to keep hiss from folding into speech.
        self.tail.extend(sound.chunks_exact(self.channels).map(|f| f.iter().sum::<f32>() / self.channels as f32));
        let mut out = Vec::with_capacity((sound.len() / self.channels) as usize * RATE / (self.step * RATE as f64) as usize + 2);
        let mean = |t: &[f32], a: usize, w: usize| t[a..a + w].iter().sum::<f32>() / w as f32;
        while self.pos as usize + self.width + 1 <= self.tail.len() {
            let i = self.pos as usize; let f = (self.pos - i as f64) as f32;
            out.push(mean(&self.tail, i, self.width) * (1.0 - f) + mean(&self.tail, i + 1, self.width) * f);
            self.pos += self.step;
        }
        let used = (self.pos as usize).min(self.tail.len());
        self.tail.drain(..used); self.pos -= used as f64;
        out
    }
}

/// Loudness, 0...1, on the same scale as the Mac app.
pub fn loudness(s: &[f32]) -> f32 { if s.is_empty() { 0.0 } else { ((s.iter().map(|x| x * x).sum::<f32>() / s.len() as f32).sqrt() * 5.0).min(1.0) } }

/// Cuts recognised text into sentences, each with the second it began. `tokens` are the model's word pieces with their times,
/// when it gives them; otherwise time is shared out by length over `length` seconds.
pub fn sentences(text: &str, tokens: &[(f32, String)], length: f64) -> Vec<(f64, String)> {
    let text = text.trim();
    let cuts = ends(text);
    let total = text.len().max(1) as f64;
    // How many bytes of visible text each token has covered, so a sentence can be matched to the token it starts on.
    let mut spots: Vec<(usize, f64)> = vec![]; let mut seen = 0;
    for (t, s) in tokens { if !s.trim_matches([' ', '▁']).is_empty() { spots.push((seen, *t as f64)); } seen += s.chars().filter(|c| !" ▁".contains(*c)).map(char::len_utf8).sum::<usize>(); }
    let solid = |s: &str| s.chars().filter(|c| !c.is_whitespace()).map(char::len_utf8).sum::<usize>();
    let trusted = !spots.is_empty() && seen == solid(text);
    let mut out = vec![]; let mut from = 0;
    for end in cuts {
        let part = text[from..end].trim();
        if !part.is_empty() {
            let at = if trusted { let n = solid(&text[..from]); spots.iter().rev().find(|s| s.0 <= n).map(|s| s.1).unwrap_or(0.0) } else { from as f64 / total * length };
            out.push((at, part.to_string()));
        }
        from = end;
    }
    out
}
fn ends(text: &str) -> Vec<usize> {
    let mut out = vec![];
    for (i, c) in text.char_indices() {
        let after = i + c.len_utf8();
        let wide = "。？！".contains(c);
        if !wide && !(".?!".contains(c) && text[after..].starts_with(char::is_whitespace)) { continue; }
        let word = text[..i].rsplit(char::is_whitespace).next().unwrap_or("").to_lowercase();
        if c == '.' && (["mr", "mrs", "ms", "dr", "st", "vs", "no", "jr", "sr", "prof"].contains(&word.as_str()) && text[..i].len() > word.len() || word.chars().count() == 1 && word.chars().all(char::is_alphabetic) && word != "i") { continue; }
        out.push(after);
    }
    if out.last() != Some(&text.len()) { out.push(text.len()); }
    out
}

/// Small repairs to what the model wrote: "about$40" gets its space back, and a listed name heard one letter off is spelled right.
pub fn tidy(text: &str, names: &[String]) -> String {
    let mut out = String::with_capacity(text.len() + 4); let mut last = ' ';
    for c in text.chars() { if "$€£".contains(c) && (last.is_lowercase() || ".,?!".contains(last)) { out.push(' '); } out.push(c); last = c; }
    let names: Vec<&str> = names.iter().flat_map(|n| n.split_whitespace()).filter(|n| n.chars().count() >= 5 && n.starts_with(char::is_uppercase)).collect();
    if names.is_empty() { return out; }
    out.split(' ').map(|w| {
        let core = w.trim_matches(|c: char| !c.is_alphanumeric());
        if !core.starts_with(char::is_uppercase) || names.contains(&core) { return w.to_string(); }
        match names.iter().find(|n| n.chars().next() == core.chars().next() && one_off(n, core)) { Some(n) => w.replacen(core, n, 1), None => w.to_string() }
    }).collect::<Vec<_>>().join(" ")
}
/// One letter changed, added or left out.
fn one_off(a: &str, b: &str) -> bool {
    let (a, b): (Vec<char>, Vec<char>) = (a.to_lowercase().chars().collect(), b.to_lowercase().chars().collect());
    let (s, l) = if a.len() <= b.len() { (&a, &b) } else { (&b, &a) };
    if l.len() - s.len() > 1 { return false; }
    let same = s.iter().zip(l.iter()).take_while(|(x, y)| x == y).count();
    s[same + usize::from(s.len() == l.len() && same < s.len())..] == l[(same + 1).min(l.len())..]
}
