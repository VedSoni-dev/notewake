'use strict';
const { invoke } = window.__TAURI__.core, { listen } = window.__TAURI__.event;
const $ = id => document.getElementById(id);
/** Builds an element. Text is always set as text, never as HTML, so nothing said in a meeting can become markup. */
function h(tag, props = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) if (v === true) e.setAttribute(k, ''); else if (typeof v === 'function') e[k] = v; else if (v != null && v !== false) k === 'class' ? e.className = v : k === 'value' ? e.value = v : e.setAttribute(k, v);
  e.append(...kids.flat().filter(k => k != null && k !== false)); return e;
}
const PATHS = { back: 'M10 3 5 8l5 5', spark: 'M8 2c.6 3.800 2.200 5.400 6 6-3.800.6-5.400 2.200-6 6-.6-3.800-2.200-5.400-6-6 3.800-.6 5.400-2.200 6-6Z', pencil: 'm3 13 .6-2.800L10.800 3 13 5.200 5.800 12.400Z', quote: 'M2.500 4h11M2.500 8h11M2.500 12h6.500', up: 'M8 13V3.500M4 7.500l4-4 4 4', doc: 'M4 2h5l3 3v9H4ZM6 8h4M6 10.800h4', folder: 'M2 4h4l1.500 1.700H14V13H2Z', cal: 'M2.500 3.500h11v10h-11ZM2.500 6.500h11M5.500 2v2.500M10.500 2v2.500', timer: 'M8 14A6 6 0 1 0 8 2a6 6 0 0 0 0 12ZM8 5v3.200l2 1.300', load: 'M8 2v7.500M5 6.500l3 3 3-3M3 9.500v4h10v-4', search: 'M7 12A5 5 0 1 0 7 2a5 5 0 0 0 0 10Zm3.6-1.4L14 14', plus: 'M8 3v10M3 8h10', home: 'M2.5 7.5 8 3l5.5 4.5V13h-11Z', tune: 'M2 5h7m3 0h2M2 11h2m3 0h7M10.5 3.5v3M5.500 9.500v3', out: 'M8 10V2.500M5 5l3-3 3 3M3 8.500V13.500h10V8.500', panel: 'M2 3h12v10H2ZM10 3v10', check: 'm3 8.500 3.500 3.500L13 4.500' };
function icon(n) { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); s.setAttribute('viewBox', '0 0 16 16'); s.setAttribute('aria-hidden', 'true'); p.setAttribute('d', PATHS[n]); s.append(p); return s; }
const iconButton = (n, label, onclick) => h('button', { class: 'icon', title: label, 'aria-label': label.replace(/ \(.*/, ''), onclick }, icon(n));
const pill = (label, onclick, look = '', more = {}) => h('button', { class: `pill ${look}`, onclick, ...more }, label);

const clock = s => { const t = Math.max(0, Math.floor(s)), p = n => String(n).padStart(2, '0'), hr = Math.floor(t / 3600); return hr ? `${hr}:${p(Math.floor(t / 60) % 60)}:${p(t % 60)}` : `${Math.floor(t / 60)}:${p(t % 60)}`; };
const time = d => new Date(d).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
const mb = n => `${Math.round(n / 1e6)} MB`;
const LANGUAGES = { en: 'English', es: 'Spanish', fr: 'French', de: 'German', it: 'Italian', pt: 'Portuguese', nl: 'Dutch', pl: 'Polish', sv: 'Swedish', da: 'Danish', fi: 'Finnish', cs: 'Czech', el: 'Greek', hu: 'Hungarian', ro: 'Romanian', uk: 'Ukrainian', ru: 'Russian', tr: 'Turkish', ar: 'Arabic', hi: 'Hindi', ja: 'Japanese', ko: 'Korean', zh: 'Chinese' };
const WRITERS = [
  ['ollama', 'This PC', 'A model you run with Ollama. Free, private, nothing leaves this PC.'],
  ['claude', 'Claude', 'Your own Claude Code sign-in. The transcript is sent to Anthropic.'],
  ['codex', 'Codex', 'Your own Codex sign-in. The transcript is sent to OpenAI.'],
  ['publik', 'publik', 'Your publik plan. The transcript is sent to publik.'],
];

const s = { info: {}, set: null, list: { rows: [], folders: [], total: 0 }, id: null, m: null, view: 'home', query: '', folder: '', live: null, starting: false, busy: null, partial: {}, focus: null, raw: true, tab: 'transcript', panel: false, answers: [], all: false };
const isLive = () => !!s.live && s.live.id === s.id;
async function call(name, args) { try { return await invoke(name, args); } catch (e) { if (e) tell(String(e)); throw e; } }
const quietly = p => p.catch(() => {});

// ---- dialogs ----
let waiting = null;
function show(title, body, buttons, onclose) {
  const d = $('ask'); if (d.open) d.close();
  d.replaceChildren(h('h2', {}, title), ...[body].flat(), h('div', { class: 'end' }, buttons)); d.setAttribute('aria-label', title);
  waiting = onclose || null; d.showModal();
}
const shut = () => $('ask').open && $('ask').close();
$('ask').addEventListener('close', () => { const w = waiting; waiting = null; if (w) w(); });
function tell(text) {
  if (!text) return;
  const mic = s.info.windows && text.includes('Let desktop apps access');
  show('Notewake', h('p', { class: 'words' }, text), [mic && pill('Open Windows settings', () => { quietly(call('reveal', { what: 'microphone' })); shut(); }), pill('OK', shut, 'full')]);
}

// ---- sidebar ----
function drawSide() {
  $('side').replaceChildren(
    h('label', { class: 'search' }, icon('search'), h('input', { id: 'query', type: 'search', placeholder: 'Search', 'aria-label': 'Search everything said', title: 'Ctrl+F', oninput: async e => { s.query = e.target.value; if (s.view !== 'home') await select(null); loadRows(); } })),
    h('div', { id: 'places', class: 'scroll' }), h('button', { class: 'place soft', title: 'Ctrl+,', onclick: openSettings }, icon('tune'), h('span', {}, 'Settings')));
}
function goHome(folder = '') { s.folder = folder; if (s.query) { s.query = ''; $('query').value = ''; loadRows(); } select(null); }
async function loadRows() { s.list = await call('rows', { query: s.query }); drawRows(); }
function drawRows() {
  const { rows, folders, total } = s.list;
  if (s.folder && !folders.includes(s.folder)) s.folder = '';
  const home = s.view === 'home' && !s.query.trim(), place = (name, pic, on, go, cls = '') => h('button', { class: `place ${on ? 'on' : ''} ${cls}`, 'aria-current': on ? 'page' : null, onclick: go }, icon(pic), h('span', {}, name));
  const now = s.live && rows.find(m => m.id === s.live.id);
  $('places').replaceChildren(place('Home', 'home', home && !s.folder, () => goHome()), ...(s.live ? [place(now?.title || 'Recording', 'timer', s.id === s.live.id, () => select(s.live.id), 'live')] : []),
    ...(folders.length ? [h('h2', {}, 'Folders'), ...folders.map(f => place(f, 'folder', home && s.folder === f, () => goHome(f)))] : []));
  if (!$('rows')) return;
  const day = d => { const a = new Date(d), n = new Date(), y = new Date(n - 864e5); return a.toDateString() === n.toDateString() ? 'Today' : a.toDateString() === y.toDateString() ? 'Yesterday' : a.toLocaleDateString([], { weekday: 'long', month: 'short', day: 'numeric' }); };
  const out = []; let last = null;
  for (const m of rows.filter(m => !s.folder || s.query.trim() || m.folder === s.folder)) {
    const g = s.query.trim() ? 'Best matches' : day(m.created);
    if (g !== last) out.push(h('h2', {}, last = g));
    const live = s.live?.id === m.id;
    out.push(h('button', { class: `row ${live ? 'live' : ''}`, onclick: () => select(m.id), oncontextmenu: e => rowMenu(e, m) },
      h('i', {}, icon(live ? 'timer' : 'doc')), h('span', {}, h('b', {}, m.title), h('small', { class: 'num' }, [live ? 'Recording' : m.duration >= 1 ? clock(m.duration) : 'Notes only', m.folder].filter(Boolean).join('  ·  '))), h('small', { class: 'num' }, time(m.created))));
  }
  if (!out.length) out.push(h('p', { class: 'soft', style: 'padding:24px 10px' }, total ? 'Nothing said or typed matches that.' : 'Your notes will collect here.'));
  $('rows').replaceChildren(...out);
}
function rowMenu(e, m) {
  e.preventDefault();
  const put = folder => quietly(call('set_folder', { id: m.id, folder }));
  menu(e.clientX, e.clientY, [
    ...s.list.folders.filter(f => f !== m.folder).map(f => [`Move to ${f}`, () => put(f)]),
    ['New folder…', () => { const i = h('input', { class: 'field', 'aria-label': 'Folder name', style: 'background:var(--shore)', onkeydown: e => { if (e.key === 'Enter') add(); } }), add = () => { if (i.value.trim()) put(i.value); shut(); }; show('New folder', i, [pill('Cancel', shut), pill('Add', add, 'full')]); i.focus(); }],
    m.folder && ['Remove from folder', () => put(null)], null,
    ['Save as Markdown…', () => quietly(call('export', { id: m.id }))],
    s.live?.id !== m.id && ['Delete', () => quietly(call('remove', { id: m.id }).then(() => { if (s.id === m.id) select(null); }))],
  ]);
}
function menu(x, y, items) {
  const el = $('menu'), back = document.activeElement;
  el.replaceChildren(...items.filter(i => i !== false && i !== undefined).map(i => i ? h('button', { role: 'menuitem', onclick: () => { hideMenu(); i[1](); } }, i[0]) : h('hr')));
  el.hidden = false; el.style.left = Math.min(x, innerWidth - el.offsetWidth - 8) + 'px'; el.style.top = Math.min(y, innerHeight - el.offsetHeight - 8) + 'px';
  el.querySelector('button').focus({ focusVisible: false }); el.back = back;
}
const hideMenu = () => { if (!$('menu').hidden) { $('menu').hidden = true; $('menu').back?.focus?.(); } };
addEventListener('mousedown', e => { if (!$('menu').contains(e.target)) hideMenu(); });
$('menu').addEventListener('keydown', e => {
  const b = [...$('menu').querySelectorAll('button')], i = b.indexOf(document.activeElement);
  if (e.key === 'ArrowDown') b[(i + 1) % b.length].focus(); else if (e.key === 'ArrowUp') b[(i - 1 + b.length) % b.length].focus(); else if (e.key === 'Escape') hideMenu(); else return;
  e.preventDefault(); e.stopPropagation();
});

// ---- choosing a meeting ----
async function select(id) {
  if (id !== s.id) { s.answers = []; s.focus = null; }
  s.id = id; s.view = id ? 'meeting' : 'home'; s.m = id ? await call('meeting', { id }) : null;
  s.raw = !s.m?.blocks.length || !!isLive(); draw();
  if (id && s.raw) $('notes')?.focus();
}
async function fresh() { const id = await call('create', { title: '' }); await loadRows(); await select(id); }
async function refresh() {
  if (!s.id) return;
  let m; try { m = await invoke('meeting', { id: s.id }); } catch { return select(null); }
  const had = JSON.stringify(s.m?.blocks), before = s.m; s.m = m;
  if (s.view !== 'meeting') return;
  if (had !== JSON.stringify(m.blocks)) { if (!m.blocks.length) s.raw = true; else if (!before?.blocks.length && !isLive()) s.raw = false; drawPage(); }
  else { drawBar(); const t = $('title'), n = $('notes'); if (t && document.activeElement !== t) t.value = m.title; if (n && document.activeElement !== n && n.value !== m.notes) { n.value = m.notes; grow(n); } drawRibbon(); }
  drawTranscript();
}

// ---- page ----
function draw() { drawRows(); drawPage(); drawPanel(); }
function drawPage() {
  if (s.view === 'settings') return drawSettings();
  const p = $('page');
  if (!s.m) {
    const lack = s.set && !s.set.models.some(m => m.id === s.set.speech && m.ready);
    p.replaceChildren(h('div', { class: 'sheet scroll home' }, h('div', {},
      h('header', {}, h('h1', {}, s.query.trim() ? 'Search' : s.folder || 'Your notes'), iconButton('load', 'Import a recording (Ctrl+O)', importFile), h('button', { class: 'pill full', title: 'Ctrl+N', onclick: fresh }, icon('plus'), 'New note')),
      s.busy && h('div', { class: 'busy soft' }, busyRow()),
      lack && !s.busy && !s.query.trim() && h('div', { class: 'card' }, h('p', {}, h('b', {}, 'Get the speech model'), h('small', { class: 'soft' }, 'One download, then everything is transcribed on this PC, even offline.')), pill('Download', needModel)),
      h('div', { id: 'rows' }))));
    drawRows();
    return;
  }
  const m = s.m, raw = s.raw || !m.blocks.length;
  const title = h('input', { id: 'title', placeholder: 'New note', 'aria-label': 'Meeting name', value: m.title, oninput: e => { m.title = e.target.value; if (s.m?.id === m.id) s.m.title = m.title; quietly(call('set_title', { id: m.id, title: e.target.value })); }, onkeydown: e => { if (e.key === 'Enter') { e.preventDefault(); $('notes')?.focus(); } } });
  const chip = (pic, text) => h('span', { class: 'chip num' }, icon(pic), text), day = new Date(m.created), version = (v, pic, label) => h('button', { role: 'radio', 'aria-checked': String(raw === v), title: label, 'aria-label': label, onclick: () => { s.raw = v; drawPage(); } }, icon(pic));
  const quick = h('input', { id: 'quick', placeholder: 'Ask about this meeting', 'aria-label': 'Ask about this meeting', value: s.quick || '', oninput: e => { s.quick = e.target.value; drawBar(); }, onkeydown: e => { if (e.key === 'Enter') send(); } });
  p.replaceChildren(
    h('div', { class: 'bar' }, h('button', { class: 'back', title: 'Back to your notes', onclick: () => select(null) }, icon('back'), s.folder || 'Home'), h('span', { class: 'gap' }),
      iconButton('out', 'Copy or save', e => { const r = e.currentTarget.getBoundingClientRect(); menu(r.right - 190, r.bottom + 4, [['Copy as Markdown', copy], ['Save as Markdown…', () => quietly(call('export', { id: m.id }))]]); }),
      iconButton('panel', 'Transcript and questions', () => { s.panel = !s.panel; drawPanel(); })),
    h('div', { class: 'sheet scroll' }, h('div', { class: 'note' }, title,
      h('div', { class: 'chips' }, chip('cal', day.toDateString() === new Date().toDateString() ? 'Today' : day.toLocaleDateString([], { month: 'short', day: 'numeric' })), m.duration >= 1 && chip('timer', clock(m.duration)), m.folder && chip('folder', m.folder), m.writtenBy && !raw && chip('spark', m.writtenBy),
        h('span', { class: 'gap' }), m.blocks.length > 0 && h('div', { class: 'seg', role: 'radiogroup', 'aria-label': 'Version' }, version(false, 'spark', 'Finished notes'), version(true, 'pencil', 'What you typed'))),
      raw ? editor(m) : m.blocks.map(b => blockRow(m, b)))),
    h('div', { id: 'dock' }, h('div', { id: 'above' }), h('div', { class: 'floats' }, h('div', { class: 'float', id: 'recorder' }), h('div', { class: 'float asker' }, quick, h('span', { id: 'shape' }), h('button', { id: 'send', 'aria-label': 'Ask', onclick: send }, icon('up'))))));
  drawBar(); drawRibbon(); if (raw) grow($('notes'));
}
const grow = n => { n.style.height = 'auto'; n.style.height = n.scrollHeight + 'px'; };
function editor(m) {
  return h('textarea', { id: 'notes', spellcheck: 'true', 'aria-label': 'Your notes', placeholder: 'Write notes…', value: m.notes,
    oninput: e => { grow(e.target); m.notes = e.target.value; if (s.m?.id === m.id) s.m.notes = m.notes; quietly(call('edit_notes', { id: m.id, text: e.target.value })); } });
}
const at = (t, label = clock(t)) => h('button', { class: 'at', title: 'See where this was said', onclick: () => jump(t) }, icon('search'), label);
/** Your words are in full ink; what was filled in is grey, with the time it was said. */
function blockRow(m, b) {
  if (b.kind === 'heading') return h('h2', { class: 'head words' }, b.text);
  const box = b.kind === 'task' && h('button', { class: 'box', role: 'checkbox', 'aria-checked': String(b.done), 'aria-label': b.done ? 'Mark not done' : 'Mark done', onclick: e => {
    b.done = !b.done; quietly(call('toggle_task', { id: m.id, block: b.id })); const n = blockRow(m, b); e.currentTarget.parentNode.replaceWith(n); n.querySelector('.box').focus({ focusVisible: false }); } }, icon('check'));
  return h('div', { class: `line ${b.kind === 'task' ? 'task' : b.mine ? 'mine' : 'said'} ${b.done ? 'done' : ''}` }, box || h('i'), h('p', { class: 'words' }, b.text), b.at != null && at(b.at));
}
function busyRow() { return [h('span', { class: 'spin' }), h('span', {}, s.busy.label + (s.busy.progress > 0.01 && s.busy.progress < 1 ? ` ${Math.floor(s.busy.progress * 100)}%` : '')), h('button', { class: 'link', onclick: () => quietly(call('cancel')) }, 'Cancel')]; }
function send() { const q = ($('quick')?.value || '').trim(); if (!q || s.busy) return; s.quick = ''; $('quick').value = ''; s.tab = 'ask'; s.panel = true; drawPanel(); drawBar(); ask(q); }
/** Five bars that follow the voice while recording. */
const bars = () => { const l = isLive() ? s.m.levels.slice(-5) : []; return h('span', { class: 'bars', id: 'bars', 'aria-hidden': 'true' }, [.25, .55, .9, .5, .3].map((v, i) => h('i', { style: `height:${Math.max(3, Math.min(16, (isLive() && l[i] != null ? Math.sqrt(l[i]) : v) * 18))}px` }))); };
/** The floating bar. The question box is left alone, so nothing typed there is lost. */
function drawBar() {
  const m = s.m; if (!$('dock') || !m) return;
  const live = isLive(), going = s.starting || s.live?.stopping, done = m.blocks.length > 0, ready = m.lines.length > 0 && !live;
  $('above').replaceChildren(...(s.busy ? [h('div', { class: 'float busy' }, busyRow())] : ready && (s.raw || !done) ? [h('button', { class: 'pill full', title: 'Ctrl+Enter', onclick: finish }, icon('spark'), done ? 'Finish them again' : 'Finish my notes')] : []));
  $('recorder').replaceChildren(
    h('button', { class: 'rec', title: live ? 'Stop (Ctrl+R)' : 'Record (Ctrl+R)', disabled: going || (s.live && !live), onclick: toggle }, going ? h('span', { class: 'spin' }) : bars(),
      h('span', { id: 'rec', class: 'num' }, live ? (s.live.stopping ? 'Finishing' : clock(s.live.elapsed)) : m.duration >= 1 ? 'Resume' : 'Record'), live && !going && h('span', { class: 'stop' })),
    iconButton('quote', 'Show the transcript', () => { s.panel = !(s.panel && s.tab === 'transcript'); s.tab = 'transcript'; drawPanel(); }));
  if (!$('shape').contains(document.activeElement)) $('shape').replaceChildren(...(ready ? [h('select', { 'aria-label': 'Kind of meeting', title: 'Rewrite the notes in another shape', disabled: !!s.busy, onchange: async e => { e.target.blur(); await saveSettings({ shape: e.target.value }); finish(); } }, s.info.templates.map(t => h('option', { selected: t === s.set?.settings.shape }, t)))] : []));
  $('send').disabled = !s.quick?.trim() || !!s.busy;
}
const segments = (items, now, pick) => h('div', { class: 'seg', role: 'radiogroup' }, items.map(([label, v]) => h('button', { role: 'radio', 'aria-checked': String(v === now), onclick: () => pick(v) }, label)));
async function copy() {
  const t = await call('markdown', { id: s.id });
  try { await navigator.clipboard.writeText(t); } catch { const a = h('textarea', { value: t }); document.body.append(a); a.select(); document.execCommand('copy'); a.remove(); }
}

/** The meeting as a wake: loudness over time, with a marker where each of your own notes was typed. Click to jump. */
const spanOf = m => Math.max(isLive() ? s.live.elapsed : m.duration, isLive() ? 60 : 1);
function drawRibbon() {
  const c = $('ribbon'), m = s.m; if (!c || !m || !c.clientWidth) return;
  const w = c.clientWidth, ht = c.clientHeight, r = devicePixelRatio || 1, x = c.getContext('2d'), css = getComputedStyle(document.documentElement), col = n => css.getPropertyValue(n).trim();
  c.width = w * r; c.height = ht * r; x.scale(r, r);
  const n = Math.floor(w / 4), span = spanOf(m);
  for (let i = 0; i < n; i++) {
    const lo = Math.floor(i / n * span), hi = Math.max(lo + 1, Math.floor((i + 1) / n * span)), v = lo < m.levels.length ? Math.max(...m.levels.slice(lo, hi)) : -1, tall = v < 0 ? 1.5 : Math.max(2, Math.sqrt(v) * (ht - 12));
    x.fillStyle = col(v < 0 ? '--hair' : '--bar'); x.beginPath(); x.roundRect(i * 4, (ht - tall) / 2, 2, tall, 1); x.fill();
  }
  const marks = Object.values(m.stamps); x.fillStyle = col('--flare');
  for (const t of marks) { const p = t / span * w; x.fillRect(p, 0, 1.5, ht); x.beginPath(); x.arc(p + .75, 3, 3, 0, 7); x.fill(); }
  if (s.focus != null) { x.fillStyle = col('--ink'); x.fillRect(s.focus / span * w, 0, 1.5, ht); }
  c.setAttribute('aria-label', `Meeting timeline, ${marks.length} of your notes marked`);
}
function ribbonClick(e) { if (s.m.duration > 0) jump(e.offsetX / e.currentTarget.clientWidth * spanOf(s.m)); }
function jump(t) { s.focus = t; const was = s.tab === 'transcript' && s.panel; s.tab = 'transcript'; s.panel = true; was ? drawTranscript() : drawPanel(); drawRibbon(); $('lit')?.scrollIntoView({ block: 'center', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' }); }

// ---- transcript and ask ----
function drawPanel() {
  const p = $('panel'); p.hidden = !s.panel || !s.m || s.view !== 'meeting'; if (p.hidden) return;
  p.replaceChildren(h('div', { class: 'bar' }, segments([['Transcript', 'transcript'], ['Ask', 'ask']], s.tab, v => { s.tab = v; drawPanel(); })), s.tab === 'transcript' && s.m.levels.length > 0 && h('canvas', { id: 'ribbon', role: 'img', onclick: ribbonClick }) || '', h('div', { class: 'scroll', id: 'talk' }));
  if (s.tab === 'transcript') { drawTranscript(); drawRibbon(); return; }
  p.append(h('div', { class: 'below' }, h('label', {}, h('input', { type: 'checkbox', checked: s.all, onchange: e => s.all = e.target.checked }), 'Search all meetings'),
    h('input', { class: 'field', id: 'question', placeholder: 'Ask a question', 'aria-label': 'Ask a question', onkeydown: e => { const q = e.target.value.trim(); if (e.key === 'Enter' && q && !s.busy) { e.target.value = ''; ask(q); } } })));
  drawAnswers();
}
function said(who, t, text, cls = '') { return h('div', { class: `said-by ${who} ${cls}` }, h('header', {}, who === 'you' ? 'You' : 'Them', t != null && h('span', { class: 'num' }, clock(t))), h('p', { class: 'words' }, text)); }
function drawTranscript() {
  const el = $('talk'); if (!el || s.tab !== 'transcript' || !s.m) return;
  const lines = s.m.lines, live = isLive(), end = el.scrollHeight - el.scrollTop - el.clientHeight < 80;
  let lit = -1; if (s.focus != null) { lines.forEach((l, i) => { if (l.start <= s.focus + .5) lit = i; }); if (lit < 0 && lines.length) lit = 0; }
  const out = lines.map((l, i) => { const e = said(l.speaker, l.start, l.text, i === lit ? 'lit' : ''); if (i === lit) e.id = 'lit'; return e; });
  if (live) for (const w of ['them', 'you']) if (s.partial[w]) out.push(said(w, null, s.partial[w], 'now'));
  if (!out.length) out.push(h('p', { class: 'soft' }, live ? 'Listening. Words appear here as people talk.' : 'Record, and the conversation appears here, transcribed on this PC.'));
  el.replaceChildren(...out); if (live && end) el.scrollTop = el.scrollHeight;
}
/** Bold, bullets and [m:ss] times that jump. Everything else stays plain text. */
function rich(text, one) {
  return text.split(/(\*\*[^*\n]+\*\*|\[\d+:\d\d(?::\d\d)?\])/).map(p => {
    if (/^\*\*/.test(p)) return h('b', {}, p.slice(2, -2));
    if (one && /^\[\d/.test(p)) return at(p.slice(1, -1).split(':').reduce((a, b) => a * 60 + +b, 0), p.slice(1, -1));
    return p;
  });
}
function drawAnswers() {
  const el = $('talk'); if (!el || s.tab !== 'ask') return;
  el.replaceChildren(...(s.answers.length ? s.answers.map(x => h('div', { class: 'answer' }, h('h3', { class: 'words' }, x.q), h('p', { class: 'words' }, x.a == null ? h('span', { class: 'soft' }, 'Looking…') : rich(x.a, x.one)))) : [h('div', { class: 'asks' },
    h('p', { class: 'soft' }, 'Ask about what was said. Answers point to the moment.'), ['What did we decide?', 'What do I owe people?', 'Draft a short follow-up email'].map(q => pill(q, () => ask(q), '', { disabled: !!s.busy })))]));
  el.scrollTop = el.scrollHeight;
}
async function ask(q) {
  const x = { q, a: null, one: !s.all }; s.answers.push(x); drawAnswers();
  try { x.a = await call('ask', { question: q, id: s.all ? null : s.id }); } catch {}
  if (x.a == null) s.answers = s.answers.filter(y => y !== x); drawAnswers();
}

// ---- recording and writing ----
async function record(id) {
  if (s.live || s.starting) return;
  s.starting = true; s.after = () => record(id); drawBar();
  try { const got = await call('record', { id }); s.tab = 'transcript'; s.partial = {}; s.starting = false; await loadRows(); await select(got); } catch {}
  s.starting = false; s.view === 'home' ? drawPage() : drawBar();
}
function toggle() { if (isLive()) { quietly(call('stop')); } else if (!s.live) { record(s.view === 'meeting' ? s.id : null); } }
const finish = () => { if (s.m?.lines.length && !s.busy && !isLive()) quietly(call('write', { id: s.id })); };
async function importFile() { try { const id = await call('import'); if (id) { await loadRows(); await select(id); } } catch {} }

const canWrite = (w, have) => w === 'ollama' ? !!have.ollama?.length : have[w];
const lacking = { ollama: have => have.ollama ? 'No model yet' : 'Ollama is not running', claude: () => 'Not installed', codex: () => 'Not installed', publik: () => 'Not signed in' };
const writerRows = (have, now, pick, group = 'writer') => h('div', { class: 'choices' }, WRITERS.map(([id, label, detail]) => h('label', { class: `choice ${canWrite(id, have) ? '' : 'off'}` },
  h('input', { type: 'radio', name: group, checked: id === now, disabled: !canWrite(id, have) && id !== now, onchange: () => pick(id) }), h('span', {}, h('b', {}, label), h('small', {}, detail)), !canWrite(id, have) && h('em', {}, lacking[id](have)))));
async function needWriter(id) {
  const have = await call('writers'); let chosen = WRITERS.map(w => w[0]).find(w => canWrite(w, have)) || '';
  show('Who finishes your notes?', [h('p', { class: 'soft' }, 'Your typed lines stay word for word. You can change this in Settings.'), writerRows(have, chosen, v => chosen = v, 'first-writer')],
    [pill('Not now', shut), pill('Use this writer', async () => { shut(); if (!chosen) return; await saveSettings({ writer: chosen }); if (id) quietly(call('write', { id })); }, 'full', { disabled: !chosen })]);
}
async function needModel() {
  await loadSettings(); const fits = s.set.models.filter(m => m.languages.includes(s.set.settings.language)); let chosen = s.set.speech;
  const go = async () => {
    await saveSettings({ speech: chosen }); const m = s.set.models.find(m => m.id === chosen), bar = h('progress', { max: 1, value: 0, 'aria-label': 'Download' }), note = h('p', { class: 'soft num' }, 'Starting…');
    s.onprogress = p => { bar.value = p; note.textContent = `${Math.round(p * m.size / 1e6)} of ${mb(m.size)}`; };
    let left = false; show('Downloading the speech model', [h('p', { class: 'soft' }, 'This happens once. It is checked when it arrives, then works without the internet.'), h('div', { style: 'padding:16px 0 8px' }, bar), note], [pill('Cancel', shut)], () => { if (!left) quietly(call('cancel')); });
    let ok = false; try { ok = await call('download', { id: chosen }); } catch { return; } finally { s.onprogress = null; left = true; }
    shut(); if (ok) { await loadSettings(); const after = s.after; s.after = null; if (after) after(); else if (s.view !== 'meeting') drawPage(); }
  };
  show('Notewake needs a speech model', [h('p', { class: 'soft' }, 'It turns speech into text on this PC, so audio never leaves it and is never saved. The download comes from Hugging Face.'),
    h('div', { class: 'choices' }, (fits.length ? fits : s.set.models).map(m => h('label', { class: 'choice' }, h('input', { type: 'radio', name: 'first-model', checked: m.id === chosen, onchange: () => chosen = m.id }), h('span', {}, h('b', {}, m.label), h('small', {}, m.detail)), h('em', {}, m.ready ? 'Ready' : mb(m.size)))))],
    [pill('Not now', () => { s.after = null; shut(); }), pill('Download', go, 'full')]);
}

// ---- settings ----
async function loadSettings() { s.set = await call('settings'); }
async function saveSettings(change) { Object.assign(s.set.settings, change); await call('save_settings', { settings: s.set.settings }); await loadSettings(); }
async function openSettings() { s.view = 'settings'; $('page').replaceChildren(); drawPanel(); drawRows(); const [, have, mics] = await Promise.all([loadSettings(), call('writers'), call('microphones')]); s.have = have; s.mics = mics; if (s.view === 'settings') drawSettings(); }
function drawSettings() {
  if (!s.have) return; const { settings: v, models, commands } = s.set, again = async c => { await saveSettings(c); const y = $('page').querySelector('.scroll').scrollTop; drawSettings(); $('page').querySelector('.scroll').scrollTop = y; };
  const pick = (label, now, items, change) => h('select', { 'aria-label': label, onchange: e => change(e.target.value) }, items.map(([id, name]) => h('option', { value: id, selected: id === now }, name)));
  const tool = (id, label) => { const note = h('span', { class: 'soft words' }, s.have[id] ? '' : 'Not installed on this PC'), copyIt = pill('Copy command', async () => { try { await navigator.clipboard.writeText(commands[id]); note.textContent = 'Copied'; } catch { note.textContent = commands[id]; } });
    return h('div', { class: 'item' }, h('b', {}, label), note, copyIt, pill('Connect', async e => { const b = e.currentTarget; b.disabled = true; note.textContent = 'Connecting…'; note.textContent = await call('connect', { tool: id }); b.disabled = false; }, 'deep', { disabled: !s.have[id] })); };
  $('page').replaceChildren(h('div', { class: 'sheet scroll set' }, h('div', {}, h('h1', {}, 'Settings'),
    h('section', {}, h('h2', {}, 'Who finishes your notes'), writerRows(s.have, v.writer, writer => again({ writer })),
      v.writer === 'ollama' && s.have.ollama?.length > 0 && pick('Ollama model', v.ollama || s.have.ollama[0], s.have.ollama.map(m => [m, m]), ollama => again({ ollama })),
      h('div', { style: 'padding-top:8px' }, h('button', { class: 'link', onclick: openSettings }, 'Look again'))),
    h('section', {}, h('h2', {}, 'Language'), h('p', { class: 'soft' }, 'What your meetings are spoken in.'), pick('Language', v.language, Object.entries(LANGUAGES), language => { const m = models.find(m => m.id === v.speech); again({ language, speech: m && !m.languages.includes(language) ? '' : v.speech }); })),
    h('section', {}, h('h2', {}, 'Speech model'), h('p', { class: 'soft' }, 'Turns speech into text on this PC. Downloaded once, then it works offline.'),
      h('div', { class: 'choices' }, models.filter(m => m.languages.includes(v.language)).map(m => h('label', { class: 'choice' }, h('input', { type: 'radio', name: 'model', checked: m.id === s.set.speech, onchange: () => again({ speech: m.id }) }), h('span', {}, h('b', {}, m.label), h('small', {}, m.detail)),
        m.ready ? h('button', { class: 'link', onclick: async e => { e.preventDefault(); try { await call('remove_model', { id: m.id }); await loadSettings(); drawSettings(); } catch {} } }, 'Remove') : h('em', {}, mb(m.size))))),
      !models.find(m => m.id === s.set.speech).ready && h('div', { style: 'padding-top:10px' }, pill('Download', needModel, 'full', { disabled: !!s.busy }))),
    h('section', {}, h('h2', {}, 'Microphone'), h('p', { class: 'soft' }, 'Your side of the conversation.'), pick('Microphone', v.microphone, [['', 'Same as Windows'], ...s.mics.map(m => [m.id, m.name])], microphone => again({ microphone }))),
    h('section', {}, h('h2', {}, 'Names to listen for'), h('textarea', { rows: 2, 'aria-label': 'Names to listen for', placeholder: 'Marisol, Oak Street, SSO', value: v.names, onchange: e => saveSettings({ names: e.target.value }) }), h('p', { class: 'soft' }, 'People, companies and jargon, separated by commas, so they are spelled right. Words you type during a meeting count too.')),
    h('section', {}, h('h2', {}, 'Let Claude or Codex read your meetings'), tool('claude', 'Claude Code'), tool('codex', 'Codex'), h('p', { class: 'soft', style: 'padding-top:10px' }, "Adds a local MCP server. It reads your meetings and can save finished notes. What it reads goes to that assistant's company.")),
    h('section', {}, h('h2', {}, 'Your data'), h('p', { class: 'soft' }, 'Audio is never saved. Notes and transcripts stay in one folder on this PC.'), h('div', { style: 'padding-top:10px' }, pill('Show my meetings in File Explorer', () => quietly(call('reveal', { what: 'meetings' }))))),
    h('section', {}, h('p', { class: 'soft' }, `Notewake ${s.info.version}, free and open source.`)))));
}

// ---- publik sign-in ----
function gateScreen(g, box) {
  box.replaceChildren(...(g.id === 'waiting' ? [h('span', { class: 'spin' })] : [h('h2', {}, g.title), g.message && h('p', {}, g.message), h('p', { class: 'soft' }, g.body), g.note && h('p', { class: 'soft' }, g.note), h('div', { style: 'display:flex;gap:8px' }, g.buttons.map((b, i) => pill(b.label, () => call('press', { action: b.action }), i ? '' : 'full')))].filter(Boolean)));
}
function onGate(g) {
  if (!s.open) { $('app').hidden = true; $('gate').hidden = false; const box = h('div', { style: 'flex-direction:column;align-items:flex-start' }); if (g) gateScreen(g, box); else box.append(h('span', { class: 'spin' })); $('gate').replaceChildren(h('div', {}, h('span', { class: 'name' }, 'Notewake'), box)); return; }
  if (!g) { if (s.offer) shut(); s.offer = false; return; }
  const box = h('div', { class: 'offer' }); gateScreen(g, box); const d = $('ask'); if (d.open) d.close(); d.replaceChildren(box); s.offer = true; d.showModal();
}
$('ask').addEventListener('cancel', e => { if (s.offer) e.preventDefault(); });
async function open() { s.open = true; $('gate').hidden = true; $('app').hidden = false; await loadSettings(); drawSide(); await loadRows(); if (s.live) await select(s.live.id); else draw(); }

// ---- events ----
const on = (n, f) => listen(n, e => f(e.payload));
async function begin() {
  await Promise.all([
    on('gate', onGate), on('open', () => s.open || open()), on('problem', tell), on('need-model', needModel), on('need-writer', needWriter),
    on('rows', () => loadRows()), on('settings', async () => { if (s.set) await loadSettings(); }),
    on('changed', id => { if (!s.open) return; loadRows(); if (!id || id === s.id) refresh(); }),
    on('finished', id => { if (id === s.id) { s.raw = false; } }),
    on('live', l => { const was = s.live; s.live = l; if (was && !l) { s.partial = {}; } drawRows(); drawBar(); drawTranscript(); }),
    on('tick', t => { if (!s.live) return; s.live.elapsed = t.elapsed; if (t.id !== s.id || !s.m) return; s.m.duration = t.elapsed; s.m.levels.push(t.level); const r = $('rec'); if (r && !s.live.stopping) r.textContent = clock(t.elapsed); $('bars')?.replaceWith(bars()); if (s.panel && s.tab === 'transcript' && !$('ribbon')) drawPanel(); drawRibbon(); }),
    on('partial', p => { if (s.live?.id !== p.id) return; s.partial[p.speaker] = p.text; if (p.text && p.id === s.id) drawTranscript(); }),
    on('busy', b => { const same = s.busy && b && s.busy.label === b.label; s.busy = b; if (b?.model && s.onprogress) s.onprogress(b.progress); if (!s.open) return; if (s.view === 'home') drawPage(); else if (s.view === 'meeting') { drawBar(); if (!same && s.tab === 'ask') drawAnswers(); } }),
    on('closing', () => show('Still recording', h('p', { class: 'soft' }, 'Closing Notewake ends this recording. What was said so far is kept.'), [pill('Keep recording', shut), pill('Stop and close', e => { e.currentTarget.disabled = true; call('stop_and_close'); }, 'full flare')])),
  ]);
  const b = await call('boot'); s.info = b; s.live = b.live; if (b.open) open(); else onGate(b.gate);
}
addEventListener('keydown', e => {
  const k = e.key.toLowerCase(), c = e.ctrlKey || e.metaKey;
  if (e.key === 'F5' || (c && 'pugjs'.includes(k) && k.length === 1)) return e.preventDefault(); // browser keys that mean nothing here
  if (!s.open || $('ask').open) { if (c && k === 'r') e.preventDefault(); return; }
  const go = c && { n: fresh, r: toggle, f: () => { $('query').focus(); $('query').select(); }, o: importFile, ',': openSettings, enter: finish }[k];
  if (go && !e.shiftKey) { e.preventDefault(); go(); }
  else if (e.key === 'Escape' && s.view === 'settings') select(s.id);
});
addEventListener('contextmenu', e => { if (!e.target.closest('input, textarea, .words')) e.preventDefault(); });
addEventListener('resize', drawRibbon);
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => setTimeout(drawRibbon, 60));
begin();
