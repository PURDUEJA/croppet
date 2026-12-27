// The Windows and Mac switches, and a browser copy of Croppet's selection, drawing and toolbar. Sizes match Sources/Croppet.
const COLORS = { Red: '#ff3b30', Yellow: '#ffcc00', Green: '#34c759', Blue: '#007aff', White: '#ffffff', Black: '#000000' };
const SIZES = { Thin: 2, Medium: 4, Thick: 8 };
const FONT = '-apple-system, system-ui, sans-serif';
const TOOLS = {
  pen: ['Freehand', 'M3 16C8 8 14 3 15 6s-8 10-5 11 8-9 9-6-4 6-2 7 3-1 4-2'],
  line: ['Line', 'M4 20 20 4'],
  arrow: ['Arrow', 'M5 19 19 5M8 5h11v11'],
  box: ['Box', 'M3 5h18v14H3z'],
  ellipse: ['Ellipse', 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z'],
  highlighter: ['Highlight', 'M4 21h16M7 17l1-5 8-9 4 4-9 8zM8 12l3 3'],
  text: ['Text', 'M3 18 8 5l5 13M5 13h6M21 10v8M21 14a3.5 4 0 1 0 0 .1'],
};
const HANDLES = [[0, 0], [.5, 0], [1, 0], [0, .5], [1, .5], [0, 1], [.5, 1], [1, 1]];
const $ = id => document.getElementById(id);
const el = (tag, props = {}, ...children) => {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children);
  return node;
};
const swatch = color => { const s = el('span', { className: 'swatch' }); s.style.background = color; return s; };
const dot = size => { const s = el('span', { className: 'dot' }); s.style.width = s.style.height = size + 3 + 'px'; return s; };

// MARK: Windows or Mac
// The page starts on the visitor's own system, or Windows if it is neither. Every switch changes the whole page.
const page = document.documentElement;
const onWindows = () => page.dataset.os === 'windows';
const switches = document.querySelectorAll('.os-switch');
switches.forEach((box, i) => {
  box.setAttribute('role', 'radiogroup');
  box.setAttribute('aria-label', box.dataset.switch + ' for');
  for (const [os, name] of [['windows', 'Windows'], ['mac', 'Mac']]) {
    const input = el('input', { type: 'radio', name: 'os-' + i, value: os, checked: page.dataset.os === os });
    input.onchange = () => {
      const before = box.getBoundingClientRect().top;
      page.dataset.os = os;
      document.querySelectorAll('.os-switch input').forEach(other => { other.checked = other.value === os; });
      $('copy-status').textContent = '';
      // Sections above may have changed height; keep the switch under the pointer.
      scrollBy({ top: box.getBoundingClientRect().top - before, behavior: 'instant' });
    };
    box.append(el('label', {}, input, el('span', { textContent: name })));
  }
});

// MARK: Practice screenshot
const stage = $('stage'), canvas = $('screen'), ctx = canvas.getContext('2d'), tools = $('tools'), actions = $('actions'), menu = $('context-menu');
const sheet = document.createElement('canvas');
const SCALE = 2;
const touch = matchMedia('(pointer: coarse)').matches;
let W = 0, H = 0, sel = null, marks = [], draft = null, drag = null, editor = null, picker = null;
let tool = touch ? null : 'box', color = 'Red', size = 'Medium';

const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);
const rect = (a, b) => ({ x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(a.x - b.x), h: Math.abs(a.y - b.y) });
const inside = (p, r) => r && p.x >= r.x && p.x <= r.x + r.w && p.y >= r.y && p.y <= r.y + r.h;
const say = text => { $('status').textContent = text; };

function drawPage(c) {
  const narrow = W < 700, side = narrow ? 36 : Math.max(200, W * .19), inner = W - side * 2;
  c.fillStyle = '#fcfaf2';
  c.fillRect(0, 0, W, H);
  c.fillStyle = '#262626';
  c.textBaseline = 'alphabetic';
  let y = narrow ? 84 : 142;
  c.font = `700 ${narrow ? 22 : 30}px ${FONT}`;
  c.fillText('Lemonade stand report', side, y);
  const cards = [['Cups sold', '248'], ['Lemons used', '96'], ['Takings', '$372']];
  const gap = narrow ? 8 : 20, cw = (inner - gap * 2) / 3, ch = narrow ? 72 : 93, pad = narrow ? 9 : 16;
  y += narrow ? 22 : 34;
  cards.forEach(([name, value], i) => {
    const x = side + i * (cw + gap);
    c.fillStyle = '#fff';
    c.beginPath(); c.roundRect(x, y, cw, ch, 12); c.fill();
    c.fillStyle = '#6b6b6b';
    c.font = `400 ${narrow ? 11 : 14}px ${FONT}`;
    c.fillText(name, x + pad, y + (narrow ? 26 : 31), cw - pad * 2);
    c.fillStyle = '#262626';
    c.font = `600 ${narrow ? 22 : 32}px ${FONT}`;
    c.fillText(value, x + pad, y + (narrow ? 54 : 71));
  });
  const floor = H - (narrow ? 62 : 110), bw = (inner - gap * 6) / 7;
  c.fillStyle = '#f2cf66';
  [60, 95, 80, 120, 150, 135, 175].forEach((height, i) => {
    const h = height * (narrow ? .85 : 1);
    c.beginPath(); c.roundRect(side + i * (bw + gap), floor - h, bw, h, 6); c.fill();
  });
}

function drawMark(c, { tool, color, size, points, text }) {
  const a = points[0], b = points[points.length - 1], w = SIZES[size];
  c.save();
  c.strokeStyle = c.fillStyle = COLORS[color];
  c.lineWidth = w;
  c.lineCap = c.lineJoin = 'round';
  c.beginPath();
  if (tool === 'text') {
    c.font = `600 ${12 + w * 3}px ${FONT}`;
    c.textBaseline = 'middle';
    c.fillText(text, a.x, a.y + (12 + w * 3) * .6);
  } else if (tool === 'arrow') {
    const length = Math.hypot(b.x - a.x, b.y - a.y);
    if (length) {
      const head = Math.min(8 + w * 3, length), ux = (b.x - a.x) / length, uy = (b.y - a.y) / length;
      const x = b.x - ux * head, y = b.y - uy * head;
      c.moveTo(b.x, b.y); c.lineTo(x - uy * head / 2, y + ux * head / 2); c.lineTo(x + uy * head / 2, y - ux * head / 2);
      c.fill();
      c.beginPath(); c.lineCap = 'butt'; c.moveTo(a.x, a.y); c.lineTo(x, y); c.stroke();
    }
  } else {
    if (tool === 'highlighter') { c.lineWidth = w * 5; c.globalAlpha = .4; }
    const r = rect(a, b);
    if (tool === 'box') { c.lineJoin = 'miter'; c.rect(r.x, r.y, r.w, r.h); }
    else if (tool === 'ellipse') c.ellipse(r.x + r.w / 2, r.y + r.h / 2, r.w / 2, r.h / 2, 0, 0, Math.PI * 2);
    else points.forEach((p, i) => i ? c.lineTo(p.x, p.y) : c.moveTo(p.x, p.y));
    c.stroke();
  }
  c.restore();
}

// MARK: Layout, as in Canvas.swift
const GAP = 10, SPACE = 6, EDGE = 8;
const hits = (a, b) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
const fits = (r, edge) => r.x >= edge && r.y >= edge && r.x + r.w <= W - edge && r.y + r.h <= H - edge;

// The actions run left from the area's bottom right corner and the tools run up from it.
// Both move to stay on the picture and clear of each other. Returns where they are.
function placeBars() {
  tools.hidden = actions.hidden = !sel || (!!drag && W >= 700);
  if (tools.hidden || W < 700) return [];
  const right = sel.x + sel.w, bottom = sel.y + sel.h;
  const row = { x: 0, y: bottom + GAP, w: actions.offsetWidth, h: actions.offsetHeight };
  let end = right;
  if (row.y + row.h > H - EDGE) row.y = sel.y - GAP - row.h;
  if (row.y < EDGE) { row.y = bottom - GAP - row.h; end -= GAP; }
  row.x = Math.max(EDGE, Math.min(end, W - EDGE) - row.w);
  const pick = places => places.find(p => fits(p, EDGE) && !hits(p, row)) ?? places[0];

  const w = tools.offsetWidth, h = tools.offsetHeight;
  let x = right + GAP, base = bottom;
  if (x + w > W - EDGE) x = sel.x - GAP - w;
  if (x < EDGE) { x = right - GAP - w; base -= GAP; }
  const y = clamp(base - h, EDGE, Math.max(EDGE, H - h - EDGE));
  const column = pick([[x, y], [row.x + row.w + SPACE, y], [x, row.y - SPACE - h], [row.x - SPACE - w, y]].map(([x, y]) => ({ x, y, w, h })));
  for (const [bar, spot] of [[actions, row], [tools, column]]) Object.assign(bar.style, { left: spot.x + 'px', top: spot.y + 'px' });

  const picker = tools.querySelector('.picker');
  if (picker) {
    // Level with its button, to the right if there is room. Its offsets count from inside the column's 1px border.
    const pw = picker.offsetWidth, ph = picker.offsetHeight, opener = picker.previousElementSibling;
    const level = column.y + 1 + opener.offsetTop + (opener.offsetHeight - ph) / 2;
    const side = column.x + w + SPACE + pw <= W - EDGE ? column.x + w + SPACE : column.x - SPACE - pw;
    const spot = pick([level, row.y - SPACE - ph, row.y + row.h + SPACE].map(y => ({ x: side, y, w: pw, h: ph })));
    Object.assign(picker.style, { left: spot.x - column.x - 1 + 'px', top: spot.y - column.y - 1 + 'px' });
  }
  return [column, row];
}

// Above the area; else inside it; else beside whichever bar is in the way.
function labelSpot(w, bars) {
  const above = { x: sel.x, y: sel.y - 27, w, h: 20 }, within = { ...above, y: sel.y + 8 };
  const beside = bars.flatMap(b => [b.x + b.w + 8, b.x - 8 - w].map(x => ({ ...within, x })));
  return [above, within, ...beside].find(p => fits(p, 0) && !bars.some(b => hits(p, b))) ?? within;
}

function draw() {
  const bars = placeBars();
  ctx.setTransform(SCALE, 0, 0, SCALE, 0, 0);
  ctx.drawImage(sheet, 0, 0, W, H);
  ctx.fillStyle = 'rgb(0 0 0 / .45)';
  ctx.beginPath(); ctx.rect(0, 0, W, H);
  if (sel) ctx.rect(sel.x, sel.y, sel.w, sel.h);
  ctx.fill('evenodd');
  if (sel) {
    ctx.save();
    ctx.beginPath(); ctx.rect(sel.x, sel.y, sel.w, sel.h); ctx.clip();
    marks.forEach(m => drawMark(ctx, m));
    if (draft) drawMark(ctx, draft);
    ctx.restore();
    ctx.lineWidth = 1;
    ctx.strokeStyle = '#fff'; ctx.strokeRect(sel.x - .5, sel.y - .5, sel.w + 1, sel.h + 1);
    for (const [x, y] of HANDLES) {
      ctx.beginPath(); ctx.arc(sel.x + sel.w * x, sel.y + sel.h * y, 4, 0, 7);
      ctx.fillStyle = '#fff'; ctx.fill(); ctx.strokeStyle = '#2b77f0'; ctx.stroke();
    }
    const label = `${Math.round(sel.w * SCALE)} × ${Math.round(sel.h * SCALE)}`;
    ctx.font = `500 11px ${FONT}`;
    const at = labelSpot(ctx.measureText(label).width + 12, bars);
    ctx.fillStyle = 'rgb(0 0 0 / .75)'; ctx.beginPath(); ctx.roundRect(at.x, at.y, at.w, at.h, 5); ctx.fill();
    ctx.fillStyle = '#fff'; ctx.textBaseline = 'middle'; ctx.fillText(label, at.x + 6, at.y + 10.5);
  }
  // On touch screens the page keeps scrolling until a drawing tool is chosen.
  canvas.style.touchAction = tool || !sel ? 'none' : 'pan-y';
}

function hint() {
  if (!sel) return say('Drag across the report to select an area.');
  const tail = touch ? ' Then tap Copy or Save.' : ' Right-click to copy.';
  say(tool === null ? (touch ? 'Pick a tool, then draw on the report.' : 'Drag the area to move it, or a dot to resize it.')
    : tool === 'text' ? (touch ? 'Tap' : 'Click') + ' the report and type.' + tail
    : 'Drag on the report to draw.' + tail);
}

function buildTools(focus) {
  const icon = d => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${d}"/></svg>`;
  const button = (name, content, run, attrs = {}) => {
    const b = el('button', { type: 'button', title: name });
    b.setAttribute('aria-label', name);
    for (const [k, v] of Object.entries(attrs)) b.setAttribute(k, v);
    typeof content === 'string' ? b.innerHTML = content : b.append(content);
    b.onclick = () => run(name);
    return b;
  };
  const pick = next => name => { tool = next; picker = null; if (next !== 'text') commitText(); buildTools(name); hint(); draw(); };
  const open = kind => name => { picker = picker === kind ? null : kind; buildTools(name); draw(); };
  const opener = (name, kind, content) => {
    const b = button(name, content, open(kind), { 'aria-expanded': picker === kind });
    if (picker !== kind) return [b];
    const items = kind === 'color' ? COLORS : SIZES;
    const row = el('div', { className: 'picker', role: 'group', ariaLabel: name }, ...Object.entries(items).map(([n, v]) =>
      button(n, kind === 'color' ? swatch(v) : dot(v), () => {
        kind === 'color' ? color = n : size = n;
        picker = null; styleEditor(); buildTools(name); draw();
      }, { 'aria-pressed': (kind === 'color' ? color : size) === n })));
    return [b, row];
  };
  tools.replaceChildren(
    button('Move selection', icon('M12 2v20M2 12h20M9 5l3-3 3 3M9 19l3 3 3-3M5 9l-3 3 3 3M19 9l3 3-3 3'), pick(null), { 'aria-pressed': tool === null }),
    ...Object.entries(TOOLS).map(([id, [name, d]]) => button(name, icon(d), pick(id), { 'aria-pressed': tool === id })),
    el('hr'), ...opener('Color', 'color', swatch(COLORS[color])), ...opener('Size', 'size', dot(SIZES[size])),
  );
  actions.replaceChildren(
    button('Undo', icon('M8 4 3 9l5 5M4 9h10a6 5.5 0 0 1 0 11h-3'), undo),
    button('Save', icon('M8 8H5v13h14V8h-3M12 2v13M8 11l4 4 4-4'), save),
    button('Copy', icon('M9 3h7l4 4v10H9zM15 3v5h5M9 7H4v14h11v-4'), copy),
    button('Cancel', icon('M5 5l14 14M19 5 5 19'), cancel),
  );
  if (focus) tools.querySelector(`:scope > [aria-label="${focus}"]`)?.focus({ preventScroll: true });
}

// MARK: Actions
function undo() {
  if (editor) removeText(); else marks.pop();
  draw();
}
function cancel() {
  removeText(); sel = null; marks = []; picker = null; buildTools(); draw(); hint();
  canvas.focus({ preventScroll: true });
}
function selectAll() {
  if (marks.length) return;
  sel = { x: 0, y: 0, w: W, h: H }; draw(); hint();
}
function image() {
  commitText();
  const out = el('canvas', { width: Math.round(sel.w * SCALE), height: Math.round(sel.h * SCALE) }), c = out.getContext('2d');
  c.setTransform(SCALE, 0, 0, SCALE, -sel.x * SCALE, -sel.y * SCALE);
  c.drawImage(sheet, 0, 0, W, H);
  marks.forEach(m => drawMark(c, m));
  return new Promise((done, fail) => out.toBlob(b => b ? done(b) : fail(new Error('No image'))));
}
async function copy() {
  if (!sel) return;
  try {
    await navigator.clipboard.write([new ClipboardItem({ 'image/png': image() })]);
    say('Copied. Paste it into a message or document.');
  } catch { say('Your browser did not allow the copy. Use Save instead.'); }
}
async function save() {
  if (!sel) return;
  const url = URL.createObjectURL(await image());
  el('a', { href: url, download: 'croppet-practice.png' }).click();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
  say('Your browser is saving the picture as a PNG.');
}

// MARK: Text
function styleEditor() {
  if (!editor) return;
  editor.style.color = COLORS[color];
  editor.style.fontSize = 12 + SIZES[size] * 3 + 'px';
}
function beginText(p) {
  editor = el('input', { className: 'type-here', ariaLabel: 'Text to add', autocomplete: 'off' });
  editor.at = p;
  Object.assign(editor.style, { left: p.x + 'px', top: p.y + 'px', width: Math.max(60, Math.min(300, W - p.x - 8)) + 'px' });
  editor.onkeydown = e => {
    e.stopPropagation();
    if (e.key === 'Enter' || e.key === 'Escape') { commitText(); canvas.focus({ preventScroll: true }); }
  };
  styleEditor();
  stage.append(editor);
  editor.focus({ preventScroll: true });
}
function removeText() { const e = editor; editor = null; e?.remove(); }
function commitText() {
  if (!editor) return;
  if (editor.value.trim()) marks.push({ tool: 'text', color, size, points: [editor.at], text: editor.value });
  removeText(); draw();
}

// MARK: Mouse, touch and keyboard
const place = e => {
  const r = canvas.getBoundingClientRect();
  return { x: clamp(Math.round(e.clientX - r.left), 0, W), y: clamp(Math.round(e.clientY - r.top), 0, H) };
};
const handleAt = p => {
  const reach = touch ? 16 : 7;
  return sel ? HANDLES.findIndex(([x, y]) => Math.abs(sel.x + sel.w * x - p.x) <= reach && Math.abs(sel.y + sel.h * y - p.y) <= reach) : -1;
};

canvas.onpointerdown = e => {
  if (e.button || e.ctrlKey) return;
  if (!menu.hidden) { menu.hidden = true; return; }
  if (picker) { picker = null; buildTools(); draw(); return; }
  const p = place(e), typing = !!editor, h = handleAt(p);
  commitText();
  if (h >= 0) drag = { kind: 'resize', spot: HANDLES[h], from: { ...sel } };
  else if (inside(p, sel)) {
    if (tool === 'text') { if (!typing) drag = { kind: 'text', p }; }
    else if (tool) { draft = { tool, color, size, points: [p] }; drag = { kind: 'draw' }; }
    else drag = { kind: 'move', p, from: { ...sel } };
  } else if (!marks.length && !typing) { drag = { kind: 'select', p, from: sel }; sel = null; }
  if (drag) canvas.setPointerCapture(e.pointerId);
  draw();
};
canvas.onpointermove = e => {
  const p = place(e);
  if (!drag) {
    const h = handleAt(p);
    canvas.style.cursor = h >= 0 ? ['nwse', 'ns', 'nesw', 'ew', 'ew', 'nesw', 'ns', 'nwse'][h] + '-resize'
      : inside(p, sel) && tool === null ? 'grab' : inside(p, sel) && tool === 'text' ? 'text' : 'crosshair';
    return;
  }
  const r = drag.from;
  if (drag.kind === 'select') sel = rect(drag.p, p);
  else if (drag.kind === 'move') sel = { ...r, x: clamp(r.x + p.x - drag.p.x, 0, W - r.w), y: clamp(r.y + p.y - drag.p.y, 0, H - r.h) };
  else if (drag.kind === 'resize') {
    const [x, y] = drag.spot;
    sel = rect({ x: x === 0 ? p.x : r.x, y: y === 0 ? p.y : r.y }, { x: x === 1 ? p.x : r.x + r.w, y: y === 1 ? p.y : r.y + r.h });
  } else if (drag.kind === 'draw') {
    if (tool === 'pen' || tool === 'highlighter') draft.points.push(p); else draft.points[1] = p;
  }
  draw();
};
canvas.onpointerup = () => {
  const done = drag;
  if (draft?.points.length > 1) marks.push(draft);
  draft = drag = null;
  if (sel && (sel.w < 3 || sel.h < 3)) sel = null;
  if (done?.kind === 'text') beginText(done.p);
  draw();
  if (done) hint();
};
canvas.onpointercancel = () => { if (drag?.from) sel = drag.from; draft = drag = null; draw(); };

canvas.oncontextmenu = e => {
  e.preventDefault();
  if (touch) return;
  const item = (name, key, run, off) => {
    const b = el('button', { type: 'button', role: 'menuitem', disabled: !!off }, name, el('span', { textContent: key, ariaHidden: 'true' }));
    b.onclick = () => { menu.hidden = true; canvas.focus({ preventScroll: true }); run(); };
    return b;
  };
  const keys = letter => onWindows() ? 'Ctrl+' + letter : '⌘' + letter;
  menu.replaceChildren(item('Copy', keys('C'), copy, !sel), item('Save…', keys('S'), save, !sel), el('hr'),
    item('Undo', keys('Z'), undo, !marks.length && !editor), item('Select Entire Screen', keys('A'), selectAll, marks.length), el('hr'), item('Cancel', onWindows() ? 'Esc' : 'esc', cancel));
  menu.hidden = false;
  // A keyboard-opened menu has no pointer position, so place() clamps it into the picture.
  const p = place(e);
  menu.style.left = Math.min(p.x, W - 224) + 'px';
  menu.style.top = Math.min(p.y, H - menu.offsetHeight - 8) + 'px';
  menu.querySelector('button:enabled').focus({ preventScroll: true });
};
menu.onkeydown = e => {
  const items = [...menu.querySelectorAll('button:enabled')], i = items.indexOf(document.activeElement);
  if (e.key === 'ArrowDown') items[(i + 1) % items.length].focus();
  else if (e.key === 'ArrowUp') items[(i - 1 + items.length) % items.length].focus();
  else if (e.key === 'Escape') { menu.hidden = true; canvas.focus({ preventScroll: true }); }
  else return;
  e.preventDefault(); e.stopPropagation();
};
document.addEventListener('pointerdown', e => { if (!menu.contains(e.target) && e.target !== canvas) menu.hidden = true; });

stage.onkeydown = e => {
  if ((e.metaKey || e.ctrlKey) && !e.shiftKey && !e.altKey) {
    const run = { c: copy, s: save, z: undo, a: selectAll }[e.key.toLowerCase()];
    if (run) { e.preventDefault(); run(); }
    return;
  }
  if (e.key === 'Escape') {
    if (picker) { const name = picker === 'color' ? 'Color' : 'Size'; picker = null; buildTools(name); draw(); } else cancel();
    return;
  }
  if (e.target !== canvas) return;
  if (e.key === 'Enter') {
    e.preventDefault();
    if (!sel) { start(); hint(); return; }
    if (!tool) return;
    const step = marks.length % 6 * 24, x = sel.x + sel.w * .35 + step, y = sel.y + sel.h * .4 + step;
    if (tool === 'text') beginText({ x, y });
    else marks.push({ tool, color, size, points: [{ x, y: y + 60 }, { x: x + 140, y }] });
    draw();
  } else if (sel && tool === null) {
    const d = { ArrowLeft: [-10, 0], ArrowRight: [10, 0], ArrowUp: [0, -10], ArrowDown: [0, 10] }[e.key];
    if (!d) return;
    e.preventDefault();
    sel.x = clamp(sel.x + d[0], 0, W - sel.w); sel.y = clamp(sel.y + d[1], 0, H - sel.h);
    draw();
  }
};

function start() {
  const narrow = W < 700, left = narrow ? 16 : Math.max(120, W * .13);
  sel = narrow ? { x: left, y: 36, w: W - 32, h: H - 64 } : { x: left, y: 66, w: W - left * 2, h: H - 128 };
  draw();
}
function layout() {
  const w = canvas.clientWidth, h = canvas.clientHeight;
  if (!w || (w === W && h === H)) return;
  W = w; H = h;
  for (const c of [canvas, sheet]) { c.width = W * SCALE; c.height = H * SCALE; }
  const c = sheet.getContext('2d');
  c.scale(SCALE, SCALE);
  drawPage(c);
  removeText(); marks = []; picker = null;
  buildTools(); start(); hint();
}
stage.hidden = false;
layout();
new ResizeObserver(layout).observe(canvas);

// MARK: Color and size for the drawn words
const markSection = $('marks');
function drawArrow(w) {
  const a = [2, 74], b = [98, 10], length = Math.hypot(b[0] - a[0], b[1] - a[1]), head = 16 + w * 3;
  const ux = (b[0] - a[0]) / length, uy = (b[1] - a[1]) / length, x = b[0] - ux * head, y = b[1] - uy * head;
  markSection.querySelector('.shaft').setAttribute('d', `M${a}L${x} ${y}`);
  markSection.querySelector('.tip').setAttribute('d', `M${b}L${x - uy * head / 2} ${y + ux * head / 2}L${x + uy * head / 2} ${y - ux * head / 2}Z`);
}
function choices(id, items, first, look, change) {
  $(id).append(...Object.entries(items).map(([name, value]) => {
    const input = el('input', { type: 'radio', name: id, checked: name === first, ariaLabel: name });
    input.onchange = () => change(value);
    return el('label', { title: name }, input, look(value));
  }));
}
choices('mark-colors', COLORS, 'Red', swatch, v => markSection.style.setProperty('--c', v));
choices('mark-sizes', SIZES, 'Medium', v => dot(v * 1.6), v => { markSection.style.setProperty('--w', v + 'px'); drawArrow(v); });
drawArrow(4);

// MARK: Install commands
$('copy-commands').onclick = async () => {
  const commands = document.querySelector(`.command pre[data-for=${page.dataset.os}] code`);
  try {
    await navigator.clipboard.writeText(commands.textContent);
    $('copy-status').textContent = `Copied. Paste into ${onWindows() ? 'PowerShell' : 'Terminal'}.`;
  } catch {
    getSelection().selectAllChildren(commands);
    $('copy-status').textContent = `Selected. Press ${onWindows() ? 'Ctrl+C' : '⌘C'} to copy.`;
  }
};
