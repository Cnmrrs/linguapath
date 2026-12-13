// Bekleme mini oyunları: ders/plan/sohbet hazırlanırken oynanır.
// Kendi tıklama işleyicisi vardır (data-g), uygulamanın yeniden çizimlerinde durumunu korur.
import { T } from './i18n.js';
import { sfx } from './sfx.js';

// Her hedef dil için başlangıç kelimeleri: [kelime, Türkçe, İngilizce]
const STARTER = {
  en: [['hello', 'merhaba'], ['thank you', 'teşekkürler'], ['water', 'su'], ['house', 'ev'], ['friend', 'arkadaş'], ['book', 'kitap'], ['good', 'iyi'], ['today', 'bugün'], ['to eat', 'yemek yemek'], ['city', 'şehir'], ['morning', 'sabah'], ['cheap', 'ucuz']],
  fr: [['bonjour', 'merhaba', 'hello'], ['merci', 'teşekkürler', 'thank you'], ['eau', 'su', 'water'], ['maison', 'ev', 'house'], ['ami', 'arkadaş', 'friend'], ['livre', 'kitap', 'book'], ['bon', 'iyi', 'good'], ["aujourd'hui", 'bugün', 'today'], ['manger', 'yemek yemek', 'to eat'], ['ville', 'şehir', 'city'], ['matin', 'sabah', 'morning'], ['pas cher', 'ucuz', 'cheap']],
  it: [['ciao', 'merhaba', 'hello'], ['grazie', 'teşekkürler', 'thank you'], ['acqua', 'su', 'water'], ['casa', 'ev', 'house'], ['amico', 'arkadaş', 'friend'], ['libro', 'kitap', 'book'], ['buono', 'iyi', 'good'], ['oggi', 'bugün', 'today'], ['mangiare', 'yemek yemek', 'to eat'], ['città', 'şehir', 'city'], ['mattina', 'sabah', 'morning'], ['economico', 'ucuz', 'cheap']],
  es: [['hola', 'merhaba', 'hello'], ['gracias', 'teşekkürler', 'thank you'], ['agua', 'su', 'water'], ['casa', 'ev', 'house'], ['amigo', 'arkadaş', 'friend'], ['libro', 'kitap', 'book'], ['bueno', 'iyi', 'good'], ['hoy', 'bugün', 'today'], ['comer', 'yemek yemek', 'to eat'], ['ciudad', 'şehir', 'city'], ['mañana', 'sabah', 'morning'], ['barato', 'ucuz', 'cheap']],
  ru: [['привет', 'merhaba', 'hello'], ['спасибо', 'teşekkürler', 'thank you'], ['вода', 'su', 'water'], ['дом', 'ev', 'house'], ['друг', 'arkadaş', 'friend'], ['книга', 'kitap', 'book'], ['хорошо', 'iyi', 'good'], ['сегодня', 'bugün', 'today'], ['есть', 'yemek yemek', 'to eat'], ['город', 'şehir', 'city'], ['утро', 'sabah', 'morning'], ['дёшево', 'ucuz', 'cheap']],
  tr: [['merhaba', 'merhaba', 'hello'], ['teşekkürler', 'teşekkürler', 'thank you'], ['su', 'su', 'water'], ['ev', 'ev', 'house'], ['arkadaş', 'arkadaş', 'friend'], ['kitap', 'kitap', 'book'], ['iyi', 'iyi', 'good'], ['bugün', 'bugün', 'today'], ['yemek', 'yemek', 'food'], ['şehir', 'şehir', 'city'], ['sabah', 'sabah', 'morning'], ['ucuz', 'ucuz', 'cheap']],
};

export function starterWords(target, appLang) {
  return (STARTER[target] || []).map(([w, tr, en]) => ({ w, m: appLang === 'tr' ? tr : (en || tr) }));
}

/** "type: prompt → answer" biçimindeki hata kaydını karta çevirir */
export function parseMistake(s) {
  const body = String(s).replace(/^[a-zA-Z]+:\s*/, '');
  const i = body.lastIndexOf(' → ');
  if (i < 0) return null;
  const q = body.slice(0, i).trim(), a = body.slice(i + 3).trim();
  return q && a ? { q, a } : null;
}

const shuffle = a => { const r = [...a]; for (let i = r.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [r[i], r[j]] = [r[j], r[i]]; } return r; };
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

// Oyun durumu modül düzeyinde: yeniden çizimde kaybolmaz
const G = { kind: null, score: 0, best: +(localStorage.getItem('lp-game-best') || 0), round: null, data: null };
let ctx = { words: [], mistakes: [], show: w => w };

function uniqWords(words) {
  const seen = new Set();
  return words.filter(x => x && x.w && x.m && x.w.toLowerCase() !== x.m.toLowerCase() && !seen.has(x.w.toLowerCase()) && seen.add(x.w.toLowerCase()));
}

function available() {
  const k = [];
  if (ctx.mistakes.length) k.push('fix');
  if (ctx.words.length >= 4) k.push('match', 'quiz');
  return k;
}

function point(n = 1) {
  G.score += n;
  if (G.score > G.best) { G.best = G.score; localStorage.setItem('lp-game-best', String(G.best)); }
}

function newRound() {
  if (G.kind === 'match') {
    const pairs = shuffle(ctx.words).slice(0, 4);
    G.round = { pairs, left: shuffle(pairs.map((p, i) => i)), right: shuffle(pairs.map((p, i) => i)), done: [], pick: null, bad: null };
  } else if (G.kind === 'quiz') {
    const ws = shuffle(ctx.words);
    const truth = Math.random() < 0.5;
    const w = ws[0], shown = truth ? w.m : ws[1].m;
    G.round = { w, shown, truth: truth || shown === w.m, answer: null };
  } else if (G.kind === 'fix') {
    const list = ctx.mistakes;
    const idx = G.round?.kind === 'fix' ? (G.round.idx + 1) % list.length : Math.floor(Math.random() * list.length);
    G.round = { kind: 'fix', idx, card: list[idx], open: false };
  }
}

function view() {
  const kinds = available();
  if (!kinds.length) return '';
  if (!kinds.includes(G.kind)) { G.kind = kinds[0]; G.round = null; }
  if (!G.round || (G.kind === 'fix') !== (G.round.kind === 'fix')) newRound();
  const label = { fix: T('Hatalarım', 'Mistakes'), match: T('Eşleştir', 'Match'), quiz: T('Doğru mu?', 'True or False?') };
  const tabs = kinds.length > 1 ? `<div class="wg-tabs" role="tablist">${kinds.map(k => `<button role="tab" aria-selected="${k === G.kind}" class="${k === G.kind ? 'on' : ''}" data-g="kind" data-v="${k}">${label[k]}</button>`).join('')}</div>` : `<div class="wg-tabs"><span class="on solo">${label[G.kind]}</span></div>`;
  const head = `<div class="wg-head"><b>${T('Beklerken oyna', 'Play while you wait')}</b><span class="wg-score num" aria-label="${T('Puan', 'Score')}">★ ${G.score}${G.best ? ` <small>· ${T('en iyi', 'best')} ${G.best}</small>` : ''}</span></div>`;
  let body = '';
  const R = G.round;
  if (G.kind === 'match') {
    const btn = (side, i) => {
      const p = R.pairs[i];
      const done = R.done.includes(i), picked = R.pick && R.pick.side === side && R.pick.i === i, bad = R.bad && R.bad.some(b => b.side === side && b.i === i);
      return `<button class="wg-chip ${done ? 'done' : ''} ${picked ? 'picked' : ''} ${bad ? 'bad' : ''}" data-g="match" data-side="${side}" data-i="${i}" ${done ? 'disabled' : ''}>${esc(side === 'l' ? ctx.show(p.w) : p.m)}</button>`;
    };
    body = `<p class="wg-hint">${T('Kelimeyi anlamıyla eşleştir.', 'Match each word with its meaning.')}</p>
      <div class="wg-match"><div>${R.left.map(i => btn('l', i)).join('')}</div><div>${R.right.map(i => btn('r', i)).join('')}</div></div>`;
  } else if (G.kind === 'quiz') {
    const res = R.answer == null ? '' : (R.answer === R.truth
      ? `<p class="wg-res ok">${T('Doğru!', 'Correct!')}</p>`
      : `<p class="wg-res no">${T('Yanlış', 'Not quite')} — <b>${esc(ctx.show(R.w.w))}</b> = ${esc(R.w.m)}</p>`);
    body = `<div class="wg-quiz"><div class="wg-word">${esc(ctx.show(R.w.w))}</div><div class="wg-eq">=</div><div class="wg-mean">${esc(R.shown)}</div></div>${res}
      <div class="wg-row">${R.answer == null
        ? `<button class="wg-btn no" data-g="quiz" data-v="0">${T('Yanlış', 'False')}</button><button class="wg-btn ok" data-g="quiz" data-v="1">${T('Doğru', 'True')}</button>`
        : `<button class="wg-btn" data-g="next">${T('Sıradaki', 'Next')}</button>`}</div>`;
  } else if (G.kind === 'fix') {
    const c = R.card;
    body = `<p class="wg-hint">${T('Önceki hatan. Doğru cevabı hatırlıyor musun?', 'A past mistake. Do you remember the right answer?')} <span class="tertiary num">${R.idx + 1}/${ctx.mistakes.length}</span></p>
      <button class="wg-card ${R.open ? 'open' : ''}" data-g="flip"><span class="wg-q">${esc(ctx.show(c.q))}</span>${R.open ? `<span class="wg-a">${esc(ctx.show(c.a))}</span>` : `<span class="wg-tap tertiary">${T('Cevabı görmek için dokun', 'Tap to reveal')}</span>`}</button>
      <div class="wg-row">${R.open ? `<button class="wg-btn no" data-g="fixres" data-v="0">${T('Bilemedim', 'Missed it')}</button><button class="wg-btn ok" data-g="fixres" data-v="1">${T('Bildim', 'Got it')}</button>` : ''}</div>`;
  }
  return head + tabs + `<div class="wg-body">${body}</div>`;
}

function draw(el) { el.innerHTML = view(); }

function onClick(e) {
  const b = e.target.closest('[data-g]');
  if (!b || !this.contains(b)) return;
  e.stopPropagation();
  const R = G.round, g = b.dataset.g;
  if (g === 'kind') { if (G.kind !== b.dataset.v) { G.kind = b.dataset.v; G.round = null; sfx('select'); } }
  else if (g === 'next') { newRound(); sfx('tap'); }
  else if (g === 'quiz' && R.answer == null) {
    R.answer = b.dataset.v === '1';
    if (R.answer === R.truth) { point(); sfx('correct'); } else sfx('wrong');
  } else if (g === 'flip') { R.open = !R.open; sfx('tap'); }
  else if (g === 'fixres') { if (b.dataset.v === '1') { point(); sfx('correct'); } else sfx('learn'); newRound(); }
  else if (g === 'match') {
    const side = b.dataset.side, i = +b.dataset.i;
    R.bad = null;
    if (!R.pick || R.pick.side === side) { R.pick = { side, i }; sfx('tap'); }
    else {
      if (R.pick.i === i) {
        R.done.push(i); R.pick = null; point();
        if (R.done.length === R.pairs.length) { sfx('combo'); draw(this); setTimeout(() => { if (G.round === R) { newRound(); draw(this); } }, 650); return; }
        sfx('correct');
      } else { R.bad = [R.pick, { side, i }]; R.pick = null; sfx('wrong'); }
    }
  }
  draw(this);
}

/** el: [data-wg] kapsayıcısı. words: [{w, m}], mistakes: ["type: q → a"], show: hedef dil metnini gösterme (çeviri yazısı) */
export function mount(el, { words = [], mistakes = [], show } = {}) {
  ctx = { words: uniqWords(words), mistakes: mistakes.map(parseMistake).filter(Boolean).slice(0, 20), show: show || (w => w) };
  if (!el.__wg) {
    el.addEventListener('click', onClick); el.__wg = true;
    if (G.round && (G.round.answer != null || G.round.done?.length === G.round.pairs?.length)) G.round = null; // yeni ekranda taze tur
  }
  draw(el);
}
