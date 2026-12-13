import { T, setLang, getLang } from './i18n.js';
import * as D from './data.js';
import * as AI from './ai.js';
import * as Cloud from './cloud.js';
import { icon as I, GOAL_ICON, SKILL_ICON, appleLogo, googleLogo } from './icons.js';
import { sfx, sfxOn, setSfx } from './sfx.js';
import * as Games from './games.js';

const $app = document.getElementById('app');
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const plain = s => String(s ?? '').replace(/^[\p{Extended_Pictographic}‍️\s]+/u, '').replace(/[\s\p{Extended_Pictographic}‍️]+$/u, '');

// =====================================================================
// Görünüm tercihleri (cihaza özel): açık/koyu, cam görünümü, kırılma
// =====================================================================
const CAN_REFRACT = /Chrome\/\d+/.test(navigator.userAgent) && !/CriOS|FxiOS/.test(navigator.userAgent);
const prefs = {
  get theme() { return localStorage.getItem('lp-theme') || 'system'; },
  get glass() { return localStorage.getItem('lp-glass') || 'regular'; },
  get refract() { return CAN_REFRACT && localStorage.getItem('lp-refract') !== '0'; },
};
function applyPrefs() {
  const root = document.documentElement;
  if (prefs.theme === 'system') delete root.dataset.theme; else root.dataset.theme = prefs.theme;
  root.dataset.glass = prefs.glass;
  root.dataset.refract = prefs.refract ? 'on' : 'off';
  const dark = prefs.theme === 'dark' || (prefs.theme === 'system' && matchMedia('(prefers-color-scheme: dark)').matches);
  document.querySelectorAll('meta[name="theme-color"]').forEach(m => { m.content = dark ? '#000000' : '#f2f2f7'; m.removeAttribute('media'); });
}
applyPrefs();
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', applyPrefs);

// =====================================================================
// Kalıcı durum (yerel önbellek + Firestore)
// =====================================================================
let cloudOn = Cloud.enabled; // Firebase yüklenemezse yerel moda düşer
const STORE = 'linguapath-v1';
const LOCAL_START = 'lp-local-start';
const defaultProgress = () => ({
  totalXP: 0, gems: 50, streak: 0, bestStreak: 0, lastGoalDay: null, streakFreezes: 1, days: {}, achievements: [],
  recentMistakes: [], tutorMessages: 0, writingsDone: 0, speakingDone: 0, perfectLessons: 0, lessonsCompleted: 0,
  motivationDay: null, motivationText: null, word: null, history: [],
});
const blank = () => ({ profile: null, plan: null, plans: {}, progress: defaultProgress(), owner: null, ownerGuest: false, rev: 0 });
// Çoklu dil: profile.languages = [{code, level}], aktif dil profile.target; diğer dillerin planları S.plans[code]
function migrateProfile(p) {
  if (!p) return null;
  if (!Array.isArray(p.languages) || !p.languages.length) p.languages = [{ code: p.target, level: p.level }];
  if (!p.languages.some(l => l.code === p.target)) p.languages.unshift({ code: p.target, level: p.level });
  if (!p.translit) p.translit = 'both';
  return p;
}
const hydrate = j => ({ ...blank(), ...j, profile: migrateProfile(j?.profile || null), plan: j?.plan || null, plans: j?.plans || {},
  progress: { ...defaultProgress(), ...(j?.progress || {}) } });

function load() {
  try { const j = JSON.parse(localStorage.getItem(STORE)); if (j) return hydrate(j); } catch { /* yok */ }
  return blank();
}
let S = load();
// Bu cihazda daha önce oturum açılmışsa Firebase'i beklemeden uygulamayı önbellekten hemen aç.
let optimistic = cloudOn && !!S.profile && !!S.owner;
const persistLocal = () => localStorage.setItem(STORE, JSON.stringify(S));
function save() {
  S.rev = Date.now();
  persistLocal();
  Cloud.save(S);
}

const syncKeysOn = () => localStorage.getItem('lp-sync-keys') !== '0';
function setKey(provider, key) {
  AI.keys.set(provider, key);
  if (syncKeysOn()) Cloud.saveSettings({ keys: { [provider]: (key || '').trim() } });
}

// =====================================================================
// Geçici arayüz durumu
// =====================================================================
const ui = {
  route: 'home', step: 0, draft: null, aiForm: null, lesson: null, chat: null, toast: null, busy: {}, editing: null, editProfile: null,
  authSheet: false, authForm: null, loadingUser: false, loadedUid: null, loadingUid: null,
};

// =====================================================================
// Gün ve ilerleme yardımcıları
// =====================================================================
const dayKey = (d = new Date()) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
const dayOffset = n => { const d = new Date(); d.setDate(d.getDate() + n); return dayKey(d); };
const P = () => S.progress;
const today = () => P().days[dayKey()] || { xp: 0, seconds: 0, lessons: 0 };
const goalMinutes = () => S.profile?.dailyMinutes || 10;
const minutesToday = () => Math.floor(today().seconds / 60);
const goalMet = () => P().lastGoalDay === dayKey();
const dailyProgress = () => (goalMet() ? 1 : Math.min(0.99, today().seconds / (goalMinutes() * 60)));
const currentStreak = () => ([dayKey(), dayOffset(-1)].includes(P().lastGoalDay) ? P().streak : 0);
const allLessons = () => (S.plan?.units || []).flatMap(u => u.lessons);
const nextLesson = () => allLessons().find(l => !l.completed) || null;
const target = () => D.TARGETS[S.profile?.target || 'en'];

// ---------- Bekleme mini oyunları ----------
const WAIT_GAME = '<div class="wait-game card" data-wg></div>';
function learnWords(content) {
  // Dersteki kelimeleri oyunlar için sakla (dil başına en fazla 80)
  const code = S.profile.target, all = P().learned || {};
  const fresh = [...(content.vocabulary || []).map(v => ({ w: v.word, m: v.meaning })),
    ...(content.exercises || []).filter(e => e.type === 'learn').map(e => ({ w: e.word, m: e.meaning }))]
    .filter(x => x.w && x.m && x.w.length <= 40).map(x => ({ w: x.w.trim(), m: String(x.m).replace(/\s*\(.*?\)\s*/g, ' ').trim().slice(0, 40) }));
  const seen = new Set(), list = [];
  for (const x of [...fresh, ...(all[code] || [])]) { const k = x.w.toLowerCase(); if (!seen.has(k)) { seen.add(k); list.push(x); } }
  all[code] = list.slice(0, 80);
  P().learned = all;
}
function mountGames() {
  const el = $app.querySelector('[data-wg]');
  if (!el) return;
  const code = S.profile?.target || ui.draft?.targets?.[0] || 'en';
  const lang = S.profile?.appLanguage || ui.draft?.appLanguage || getLang();
  const learned = (S.profile && P().learned?.[code]) || [];
  const words = learned.length >= 8 ? learned : [...learned, ...Games.starterWords(code, lang)];
  const mode = S.profile ? scriptMode() : (D.TARGETS[code].script ? 'both' : 'off');
  const show = w => (mode === 'off' || !D.hasCyrillic(w) ? w : mode === 'latin' ? D.translit(w) : `${w} (${D.translit(w)})`);
  const mistakes = S.profile ? P().recentMistakes.filter(m => !/^(speaking|writing)/.test(m)) : [];
  Games.mount(el, { words, mistakes, show });
}
const locale = () => (getLang() === 'tr' ? 'tr-TR' : 'en-US');
// Latin harfleriyle yazım (Rusça vb.): 'both' = asıl yazı + altında Latin, 'latin' = yalnız Latin, 'off' = kapalı
const scriptMode = () => (target().script ? S.profile?.translit || 'both' : 'off');
const scriptOn = () => scriptMode() !== 'off';
/** Tamamen hedef dilde olan metin: alt satırda Latin karşılığı */
const tlb = (text, cls = '') => {
  const m = scriptMode();
  if (m === 'off' || !D.hasCyrillic(text)) return esc(text);
  if (m === 'latin') return esc(D.translit(text));
  return `${esc(text)}<span class="translit ${cls}">${esc(D.translit(text))}</span>`;
};
/** Tek satırlık metin (seçenek, kelime kutusu): 'both' modunda küçük ikinci satır */
const tlw = text => tlb(text, 'tw');
/** Karışık metin (açıklama, gramer): Kiril parçalarının yanına parantez içinde Latin */
const tli = text => {
  const m = scriptMode();
  if (m === 'off' || !D.hasCyrillic(text)) return esc(text);
  if (m === 'latin') return esc(D.translit(text));
  return esc(text).replace(/[\u0400-\u04FF][\u0400-\u04FF'’\- ]*[\u0400-\u04FF]|[\u0400-\u04FF]/g, w => `${w} <i class="translit-inline">(${esc(D.translit(w))})</i>`);
};

function addActivity(xp, seconds, lessons, skill) {
  const d = { ...today() };
  d.xp += xp; d.seconds += seconds; d.lessons += lessons;
  if (skill) d.sk = { ...(d.sk || {}), [skill]: ((d.sk || {})[skill] || 0) + seconds }; // Bugün halkası: beceri başına süre
  P().days[dayKey()] = d;
  P().totalXP += xp;
  evaluateGoal();
  const cutoff = dayOffset(-90);
  for (const key of Object.keys(P().days)) if (key < cutoff) delete P().days[key];
}

// Günlük hedef: en az 1 ders + hedef dakika
function evaluateGoal() {
  if (goalMet()) return;
  const d = today();
  if (d.lessons < 1 || d.seconds < goalMinutes() * 60) return;
  P().streak = P().lastGoalDay === dayOffset(-1) ? P().streak + 1 : 1;
  P().lastGoalDay = dayKey();
  P().bestStreak = Math.max(P().bestStreak, P().streak);
  P().gems += 10;
}

function refreshStreak() {
  const last = P().lastGoalDay;
  if (!last || last === dayKey() || last === dayOffset(-1) || P().streak === 0) return;
  if (last === dayOffset(-2) && P().streakFreezes > 0) {
    P().streakFreezes -= 1;
    P().lastGoalDay = dayOffset(-1);
    toast(T(`Seri dondurucu kullanıldı — ${P().streak} günlük serin korundu`, `Streak freeze used — your ${P().streak}-day streak is safe`), 'snow');
  } else {
    P().streak = 0;
  }
  save();
}

function checkAchievements() {
  const unlocked = [];
  for (const a of D.ACHIEVEMENTS) {
    if (!P().achievements.includes(a.id) && a.ok(P())) { P().achievements.push(a.id); P().gems += 20; unlocked.push(a); }
  }
  return unlocked;
}

function addHistory(entry) {
  P().history = [{ ...entry, at: Date.now() }, ...(P().history || [])].slice(0, 30);
}

function recordLesson(spec, correct, total, seconds, mistakes, writing, speaking) {
  const accuracy = total === 0 ? 1 : correct / total;
  const perfect = total > 0 && correct === total;
  let xp = 10 + correct * 5 + (perfect ? 15 : 0);
  if (currentStreak() >= 7) xp = Math.round(xp * 1.2);
  const gems = 5 + (perfect ? 10 : 0);
  for (const u of S.plan?.units || []) {
    const l = u.lessons.find(x => x.id === spec.id);
    if (l) { l.completed = true; l.bestScore = Math.max(l.bestScore || 0, Math.round(accuracy * 100)); }
  }
  P().lessonsCompleted += 1;
  if (perfect) P().perfectLessons += 1;
  P().writingsDone += writing;
  P().speakingDone += speaking;
  P().recentMistakes = [...mistakes, ...P().recentMistakes].slice(0, 30);
  P().gems += gems;
  const was = goalMet();
  addActivity(xp, seconds, 1, spec.skill);
  const achievements = checkAchievements();
  addHistory({ type: 'lesson', title: spec.title, skill: spec.skill, score: Math.round(accuracy * 100), xp });
  save();
  Cloud.logSession({ type: 'lesson', lessonId: spec.id, title: spec.title, skill: spec.skill, correct, total, seconds, xp, mistakes, target: S.profile.target });
  return { xp, gems, accuracy, seconds, goalJustMet: !was && goalMet(), streak: currentStreak(), achievements };
}

function recordTutor(c, seconds) {
  const userMessages = c.userCount;
  if (seconds < 20 && userMessages === 0) return;
  P().tutorMessages += userMessages;
  const was = goalMet();
  const xp = Math.min(userMessages * 5, 60);
  addActivity(xp, Math.min(seconds, 1800), 0, 'speaking');
  const ach = checkAchievements();
  if (userMessages > 0) addHistory({ type: 'chat', title: c.scenario.title, skill: 'speaking', xp });
  if (!was && goalMet()) toast(T('Günlük hedef tamamlandı', 'Daily goal complete'), 'flame');
  else if (ach[0]) toast(ach[0].t(), 'trophy');
  save();
  if (userMessages > 0) {
    Cloud.logSession({ type: 'chat', scenario: c.scenario.id, title: c.scenario.title, seconds, xp, target: S.profile.target,
      messages: c.messages.slice(-60).map(m => ({ user: !!m.user, text: m.text, ...(m.correction ? { correction: m.correction } : {}) })) });
  }
}

// =====================================================================
// Ses: TTS ve konuşma tanıma
// =====================================================================
function speak(text, slow = false) {
  if (!('speechSynthesis' in window) || !text) return;
  speechSynthesis.cancel();
  const u = new SpeechSynthesisUtterance(text);
  const lang = target().speech;
  u.lang = lang;
  const voice = speechSynthesis.getVoices().find(v => v.lang.replace('_', '-').toLowerCase().startsWith(lang.slice(0, 2)));
  if (voice) u.voice = voice;
  u.rate = slow ? 0.6 : 0.95;
  speechSynthesis.speak(u);
}
if ('speechSynthesis' in window) speechSynthesis.getVoices();

const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
let recognizer = null;
function startListening(onText, onEnd) {
  if (!SR) { toast(T('Bu tarayıcı konuşma tanımayı desteklemiyor. Chrome veya Safari dene, ya da yazarak cevapla.', "This browser doesn't support speech recognition. Try Chrome or Safari, or type your answer.")); return false; }
  stopListening();
  const rec = new SR();
  recognizer = rec;
  rec.lang = target().speech;
  rec.interimResults = true;
  rec.continuous = false;
  // Bazı tarayıcılar (iOS Safari, Android) sustuktan sonra kendiliğinden durmaz:
  // son sözden 1,4 sn sonra, hiç konuşulmazsa 7 sn sonra, en fazla 20 sn sonra durdur.
  let silence = setTimeout(() => stopListening(), 7000);
  const hardStop = setTimeout(() => stopListening(), 20000);
  rec.onresult = e => {
    let t = ''; let final = true;
    for (const r of e.results) { t += r[0].transcript; if (!r.isFinal) final = false; }
    onText(t);
    clearTimeout(silence);
    silence = setTimeout(() => stopListening(), final ? 300 : 1400);
  };
  rec.onspeechend = () => { clearTimeout(silence); silence = setTimeout(() => stopListening(), 500); };
  rec.onerror = e => { if (e.error === 'not-allowed') toast(T('Mikrofon izni verilmedi.', 'Microphone permission denied.')); };
  rec.onend = () => { clearTimeout(silence); clearTimeout(hardStop); if (recognizer === rec) recognizer = null; sfx('micOff'); onEnd(); };
  try { rec.start(); } catch { recognizer = null; clearTimeout(silence); clearTimeout(hardStop); return false; }
  sfx('micOn');
  return true;
}
function stopListening() {
  const rec = recognizer;
  if (!rec) return;
  try { rec.stop(); } catch { /* */ }
  // stop() bazen onend tetiklemez: kısa süre sonra zorla kapat
  setTimeout(() => { if (recognizer === rec) { try { rec.abort(); } catch { /* */ } } }, 800);
}

// =====================================================================
// Yükleme çubukları
// =====================================================================
// Büyük çubuk: tahmini süreye göre ilerler (1 - e^(-t/τ)), iş bitince %100'e tamamlanır.
const barStarts = {};
const loadBar = (key, est, cls = '') => {
  if (!barStarts[key]) barStarts[key] = Date.now();
  return `<div class="loadbar ${cls}" data-start="${barStarts[key]}" data-est="${est}" role="progressbar" aria-label="${T('Yükleniyor', 'Loading')}"><i></i></div>`;
};
const clearBar = key => { delete barStarts[key]; };
function tickBars() {
  const now = Date.now();
  document.querySelectorAll('.loadbar[data-start]').forEach(b => {
    const t = (now - Number(b.dataset.start)) / 1000, est = Number(b.dataset.est) || 8;
    const p = 1 - Math.exp(-t / (est / 2.2));
    const pct = Math.min(97, 4 + p * 93);
    b.firstElementChild.style.width = pct + '%';
    b.setAttribute('aria-valuenow', Math.round(pct));
    const lbl = b.parentElement?.querySelector('.loadpct');
    if (lbl) lbl.textContent = `%${Math.round(pct)}`;
  });
  requestAnimationFrame(tickBars);
}
requestAnimationFrame(tickBars);
// Üstte ince ağ çubuğu: herhangi bir yapay zekâ isteği sürerken
const netbar = document.createElement('div');
netbar.id = 'netbar'; netbar.setAttribute('aria-hidden', 'true');
document.body.appendChild(netbar);
AI.onActivity(n => netbar.classList.toggle('on', n > 0));

// =====================================================================
// Ders ön yükleme: sıradaki ders arka planda hazırlanır, açınca anında başlar
// =====================================================================
const LCACHE = 'lp-lesson-cache';
const lessonKey = spec => `${S.profile?.target}:${S.profile?.level}:${S.profile?.appLanguage}:${spec.id}`;
const lcacheAll = () => { try { return JSON.parse(localStorage.getItem(LCACHE)) || {}; } catch { return {}; } };
function lcacheTake(k) { const all = lcacheAll(); const c = all[k]; if (c) { delete all[k]; localStorage.setItem(LCACHE, JSON.stringify(all)); } return c?.content || null; }
function lcachePut(k, content) {
  const all = lcacheAll(); all[k] = { content, at: Date.now() };
  const keys = Object.keys(all).sort((a, b) => all[b].at - all[a].at);
  for (const old of keys.slice(4)) delete all[old];
  try { localStorage.setItem(LCACHE, JSON.stringify(all)); } catch { localStorage.removeItem(LCACHE); }
}
const inflight = {};
function fetchLesson(spec) {
  const k = lessonKey(spec);
  if (!inflight[k]) inflight[k] = AI.generateLesson(spec, S.profile, P().recentMistakes).finally(() => { delete inflight[k]; });
  return inflight[k];
}
let prefetchTimer = null;
function prefetchNext(delay = 1200) {
  clearTimeout(prefetchTimer);
  prefetchTimer = setTimeout(async () => {
    const n = nextLesson();
    if (!n || !S.profile || !AI.keys.get(S.profile.aiProvider) || ui.lesson) return;
    const k = lessonKey(n);
    if (lcacheAll()[k] || inflight[k]) return;
    try { lcachePut(k, await fetchLesson(n)); } catch { /* sessiz: açınca tekrar denenir */ }
  }, delay);
}

// =====================================================================
// Metin karşılaştırma ve değerlendirme
// =====================================================================
const norm = s => String(scriptOn() ? D.translit(s).replace(/'/g, '') : s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
  .replace(/[^\p{L}\p{N}\s]/gu, ' ').replace(/\s+/g, ' ').trim();
const same = (a, b) => norm(a) === norm(b);
function similarity(a, b) {
  const x = norm(a).split(' ').filter(Boolean), y = norm(b).split(' ').filter(Boolean);
  if (!x.length && !y.length) return 1;
  if (!x.length || !y.length) return 0;
  let prev = Array.from({ length: y.length + 1 }, (_, i) => i);
  for (let i = 1; i <= x.length; i++) {
    const cur = [i];
    for (let j = 1; j <= y.length; j++) cur[j] = x[i - 1] === y[j - 1] ? prev[j - 1] : Math.min(prev[j - 1], prev[j], cur[j - 1]) + 1;
    prev = cur;
  }
  return 1 - prev[y.length] / Math.max(x.length, y.length);
}

async function aiCheck(ex, user, mode, fallbackCorrect) {
  try {
    const fb = await AI.evaluate(mode, `${ex.instruction}\n${ex.prompt}`, ex.answer, user, S.profile);
    return { correct: fb.correct, feedback: fb.feedback || ex.explanation, correctAnswer: fb.correct ? null : ex.answer,
      corrected: fb.corrected && !same(fb.corrected, user) ? fb.corrected : null, score: fb.score };
  } catch {
    return { correct: fallbackCorrect, feedback: T('(Çevrimdışı kontrol) ', '(Offline check) ') + (ex.explanation || ''), correctAnswer: ex.answer };
  }
}

async function textual(ex, user, mode) {
  const cands = [ex.answer, ...(ex.acceptableAnswers || [])].filter(Boolean);
  if (cands.some(c => same(user, c))) return { correct: true, feedback: ex.explanation };
  const best = Math.max(0, ...cands.map(c => similarity(user, c)));
  return aiCheck(ex, user, mode, best >= 0.85);
}

async function evaluateExercise(ex, r) {
  const answer = ex.answer || '';
  const right = { correct: true, feedback: ex.explanation };
  const wrong = { correct: false, feedback: ex.explanation, correctAnswer: answer };
  switch (ex.type) {
    case 'grammarTip': return { correct: true, uncounted: true };
    case 'multipleChoice': return r?.type === 'choice' && same(r.value, answer) ? right : wrong;
    case 'fillBlank': {
      const v = r?.value || '';
      if (same(v, answer)) return right;
      if (!ex.options?.length) return textual(ex, v, 'translation');
      return wrong;
    }
    case 'reorder': {
      const v = r?.value || '';
      return same(v, answer) || (ex.acceptableAnswers || []).some(a => same(v, a)) ? right : wrong;
    }
    case 'translate': return textual(ex, r?.value || '', 'translation');
    case 'listening': return textual(ex, r?.value || '', 'listening');
    case 'reading': {
      const qs = ex.questions || [];
      const picked = r?.value || [];
      const ok = qs.filter((q, i) => same(picked[i], q.answer)).length;
      const missed = qs.map((q, i) => (same(picked[i], q.answer) ? null : `• ${q.question}\n  → ${q.answer}`)).filter(Boolean);
      return { correct: ok / Math.max(1, qs.length) >= 0.66, score: Math.round((ok / Math.max(1, qs.length)) * 100),
        feedback: T(`${qs.length} sorudan ${ok} doğru.`, `${ok} of ${qs.length} correct.`) + (missed.length ? '\n' + missed.join('\n') : '') };
    }
    case 'speaking': {
      if (r?.type === 'skipped') return { correct: true, uncounted: true, feedback: T('Sorun değil, sonra tekrar deneriz.', "No problem, we'll try again later.") };
      const said = r?.value || '';
      const sim = similarity(said, answer);
      const pct = Math.round(sim * 100);
      if (sim >= 0.75) return { correct: true, score: pct, feedback: T(`Telaffuzun anlaşılır (%${pct} eşleşme).`, `Clearly understood (${pct}% match).`) + (ex.explanation ? '\n' + ex.explanation : '') };
      return aiCheck(ex, said, 'speaking', sim >= 0.5);
    }
    case 'writing': return aiCheck(ex, r?.value || '', 'writing', true);
    default: return right;
  }
}

// =====================================================================
// Bildirim (üstte cam kapsül)
// =====================================================================
let toastTimer = null;
function toast(msg, ic = null) {
  ui.toast = { msg: plain(msg), ic };
  renderToast();
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { ui.toast = null; renderToast(); }, 3600);
}
function renderToast() {
  let el = document.getElementById('toast');
  if (!el) { el = document.createElement('div'); el.id = 'toast'; el.setAttribute('role', 'status'); document.body.appendChild(el); }
  if (ui.toast) el.innerHTML = `${ui.toast.ic ? I(ui.toast.ic, 18) : ''}<span>${esc(ui.toast.msg)}</span>`;
  el.className = ui.toast ? 'show' : '';
}

// =====================================================================
// Ortak bileşenler
// =====================================================================
let ringSeq = 0;
const ring = (p, size = 96, stroke = 12, a = 'var(--ring-a)', b = 'var(--ring-b)') => {
  const r = (size - stroke) / 2, c = 2 * Math.PI * r, id = 'rg' + (ringSeq++);
  return `<svg class="ring" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">
    <defs><linearGradient id="${id}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs>
    <circle cx="${size / 2}" cy="${size / 2}" r="${r}" stroke-width="${stroke}" class="ring-bg"/>
    <circle cx="${size / 2}" cy="${size / 2}" r="${r}" stroke-width="${stroke}" stroke="url(#${id})" stroke-linecap="round" fill="none"
      stroke-dasharray="${c}" stroke-dashoffset="${c * (1 - Math.max(0.001, p))}" transform="rotate(-90 ${size / 2} ${size / 2})"/></svg>`;
};
const chip = (ic, value, cls = '') => `<span class="chip-stat ${cls}">${I(ic, 16)}<b>${esc(value)}</b></span>`;
const speakBtn = (text, slow = false, size = '') => `<button class="round-btn ${size}" data-act="speak" data-text="${esc(text)}" ${slow ? 'data-slow="1"' : ''} aria-label="${slow ? T('Yavaş dinle', 'Listen slowly') : T('Dinle', 'Listen')}">${I(slow ? 'slow' : 'speaker', size === 'xl' ? 34 : 20)}</button>`;
const skillBadge = (k, size = 40) => `<span class="skill-badge" style="--c:${D.SKILLS[k].color};width:${size}px;height:${size}px">${I(SKILL_ICON[k], Math.round(size * 0.5))}</span>`;
const glyph = (size = 84) => `<div class="glyph" style="--s:${size}px"><span>Aa</span></div>`;
const minutesLabel = m => T(`${m} dk`, `${m} min`);
const APP_VERSION = 'v2.2';

// =====================================================================
// GİRİŞ / HESAP
// =====================================================================
function newAuthForm(mode = 'welcome') { return { mode, email: localStorage.getItem('lp-last-email') || '', password: '', name: '', busy: null, error: null, info: null }; }

function renderAuth(asSheet = false) {
  if (!ui.authForm) ui.authForm = newAuthForm();
  const f = ui.authForm;
  const lang = getLang();
  const user = Cloud.state.user;
  const upgrading = asSheet && user?.isGuest;
  const busy = k => (f.busy === k ? `<span class="spinner"></span>` : '');
  const err = `${f.error ? `<p class="form-error" role="alert">${esc(f.error)}</p>` : ''}${f.info ? `<p class="form-info" role="status">${esc(f.info)}</p>` : ''}`;

  if (f.mode === 'welcome' && !asSheet) {
    return `<div class="auth"><div class="nav-row end"><div class="seg mini">${Object.entries(D.APP_LANGS).map(([k]) => `<button class="${lang === k ? 'on' : ''}" data-act="authLang" data-v="${k}">${k.toUpperCase()}</button>`).join('')}</div></div>
      <div class="auth-hero">${glyph(96)}
        <h1 class="display">LinguaPath</h1>
        <p class="secondary">${T('Neden öğrenmek istediğini söyle, sana özel bir program hazırlayalım.', "Tell us why you're learning, and we'll build a program just for you.")}</p></div>
      <div class="auth-actions">
        <button class="btn-tint wide" data-act="authGuest" ${f.busy ? 'disabled' : ''}>${busy('guest')}${T('Başla', 'Get Started')}</button>
        <button class="link center-block" data-act="authMode" data-v="choose" ${f.busy ? 'disabled' : ''}>${T('Hesabım Var', 'I Have an Account')}</button>${err}
      </div>
      <p class="fineprint">${cloudOn
        ? T('Hesap açmadan başlarsın. İlerlemeni kaydetmek istediğinde Apple, Google veya e-postayla hesap oluşturursun.', 'You start without an account. When you want to keep your progress, create one with Apple, Google or email.')
        : T('Hesap sistemi henüz kurulmadı — şimdilik veriler bu tarayıcıda saklanır.', "Accounts aren't set up yet — for now, data is kept in this browser.")}</p>
    </div>`;
  }
  if (f.mode === 'choose' || f.mode === 'welcome') f.mode = upgrading ? 'signup' : 'signin';
  const dismiss = asSheet ? `data-act="closeAuthSheet"` : `data-act="authMode" data-v="welcome"`;
  const head = `${asSheet ? '<div class="grabber" aria-hidden="true"></div>' : ''}<div class="sheet-head"><span></span>${glyph(48)}<button class="link" ${dismiss}>${asSheet ? T('Şimdi Değil', 'Not Now') : T('Geri', 'Back')}</button></div>`;

  if (f.mode === 'reset') {
    return `<div class="auth ${asSheet ? 'as-sheet' : ''}">${head}
      <h1 class="title1 center">${T('Şifreni Sıfırla', 'Reset Password')}</h1>
      <p class="secondary center">${T('E-posta adresine bir şifre sıfırlama bağlantısı göndereceğiz.', "We'll email you a link to reset your password.")}</p>
      <form class="list-card form-group" data-form="auth" novalidate><label class="field-row"><input type="email" data-input="auth:email" value="${esc(f.email)}" autocomplete="email" inputmode="email" autocapitalize="off" placeholder="${T('E-posta', 'Email')}" aria-label="${T('E-posta', 'Email')}" required></label></form>${err}
      <button class="btn-tint wide" data-act="authSubmit" ${f.busy ? 'disabled' : ''}>${busy('email')}${T('Bağlantı Gönder', 'Send Link')}</button>
      <button class="link center-block" data-act="authMode" data-v="signin">${T('Girişe Dön', 'Back to Sign In')}</button></div>`;
  }
  const signup = f.mode === 'signup';
  return `<div class="auth ${asSheet ? 'as-sheet' : ''}">${head}
    <h1 class="title1 center">${upgrading ? T('İlerlemeni Kaydet', 'Save Your Progress') : T('Giriş Yap', 'Sign In')}</h1>
    <p class="secondary center">${upgrading ? T('Planın, serin ve sohbetlerin kaybolmaz, tüm cihazlarında seninle olur.', 'Your plan, streak and chats are never lost and follow you on every device.')
      : T('Planın ve ilerlemen hesabında saklanır ve tüm cihazlarında eşitlenir.', 'Your plan and progress are kept in your account and synced across devices.')}</p>
    <button class="btn-apple" data-act="authApple" ${f.busy ? 'disabled' : ''}>${busy('apple') || appleLogo(18)}<span>${T('Apple ile Devam Et', 'Continue with Apple')}</span></button>
    <button class="btn-outline" data-act="authGoogle" ${f.busy ? 'disabled' : ''}>${busy('google') || googleLogo(18)}<span>${T('Google ile Devam Et', 'Continue with Google')}</span></button>
    <div class="divider"><span>${T('veya', 'or')}</span></div>
    <div class="seg" role="tablist"><button class="${signup ? 'on' : ''}" role="tab" aria-selected="${signup}" data-act="authMode" data-v="signup">${T('Hesap Oluştur', 'Create Account')}</button><button class="${signup ? '' : 'on'}" role="tab" aria-selected="${!signup}" data-act="authMode" data-v="signin">${T('Giriş Yap', 'Sign In')}</button></div>
    <form class="list-card form-group" data-form="auth" novalidate>
      <label class="field-row"><input type="email" data-input="auth:email" value="${esc(f.email)}" autocomplete="email" inputmode="email" autocapitalize="off" placeholder="${T('E-posta', 'Email')}" aria-label="${T('E-posta', 'Email')}" required></label>
      <label class="field-row"><input type="password" data-input="auth:password" value="${esc(f.password)}" autocomplete="${signup ? 'new-password' : 'current-password'}" placeholder="${signup ? T('Şifre (en az 6 karakter)', 'Password (6+ characters)') : T('Şifre', 'Password')}" aria-label="${T('Şifre', 'Password')}" required></label>
    </form>${err}
    <button class="btn-tint wide" data-act="authSubmit" ${f.busy ? 'disabled' : ''}>${busy('email')}${signup ? T('Hesap Oluştur', 'Create Account') : T('Giriş Yap', 'Sign In')}</button>
    ${signup ? '' : `<button class="link center-block" data-act="authMode" data-v="reset">${T('Şifremi Unuttum', 'Forgot Password?')}</button>`}
    <p class="fineprint">${upgrading ? T('Misafir olarak yaptığın her şey yeni hesabına taşınır.', 'Everything you did as a guest moves to your new account.')
      : cloudOn ? T('Daha önce misafir olarak başladıysan, bu cihazdaki ilerlemen hesabına taşınır.', 'If you started as a guest, your progress on this device moves to your account.')
        : T('Hesap sistemi henüz kurulmadı — şimdilik veriler bu tarayıcıda saklanır.', "Accounts aren't set up yet — for now, data is kept in this browser.")}</p>
  </div>`;
}

async function runAuth(kind, fn) {
  const f = ui.authForm;
  f.busy = kind; f.error = null; f.info = null; render();
  try {
    await fn();
    if (ui.authForm === f) { f.busy = null; }
    if (ui.authSheet && Cloud.state.user && !Cloud.state.user.isGuest) {
      ui.authSheet = false; ui.authForm = null;
      toast(T('Hesabın bağlandı — ilerlemen artık bulutta', 'Account connected — your progress is now in the cloud'), 'cloudCheck');
    }
  } catch (e) {
    f.busy = null;
    if (e.code !== 'auth/popup-closed-by-user' && e.code !== 'auth/cancelled-popup-request') f.error = e.message;
  }
  render();
}

function providerLabel(u) {
  if (!u) return T('Yerel mod', 'Local mode');
  return { guest: T('Misafir', 'Guest'), 'google.com': 'Google', 'apple.com': 'Apple', password: T('E-posta', 'Email') }[u.provider] || u.provider;
}

// Oturum değişince verileri yükle / birleştir
async function onUser(user) {
  if (user && !cloudOn) cloudOn = true; // yavaş başlatma sonrası geç gelen oturum
  if (!user) {
    optimistic = false;
    ui.loadedUid = null; ui.loadingUser = false;
    render();
    return;
  }
  if (user.email) localStorage.setItem('lp-last-email', user.email);
  if (S.owner !== user.uid) optimistic = false;
  // Hızlı yol: aynı kullanıcı ve önbellekte profil var → hemen göster, buluttakini arka planda getir
  if (ui.loadedUid !== user.uid && ui.loadingUid !== user.uid && S.owner === user.uid && S.profile) {
    ui.loadedUid = user.uid;
    S.ownerGuest = user.isGuest;
    if (!user.isGuest && !S.profile.name && user.name) S.profile.name = user.name.split(' ')[0];
    refreshStreak();
    render();
    loadMotivation();
    prefetchNext(2500);
    Cloud.loadUserData(user.uid, 15000).then(({ data, settings }) => {
      if (S.owner !== user.uid) return;
      if (settings?.keys && syncKeysOn()) for (const [p, k] of Object.entries(settings.keys)) if (k && AI.PROVIDERS[p]) AI.keys.set(p, k);
      if (data && (data.rev || 0) > (S.rev || 0)) applyRemote(data);
      else if (!data || (S.rev || 0) > (data.rev || 0)) save(); // bu cihazdaki daha yeni ilerlemeyi buluta yaz
    }).catch(() => {});
    return;
  }
  if (ui.loadingUid === user.uid) return;
  if (ui.loadedUid === user.uid) {
    // Aynı kullanıcı (ör. misafir hesabı kalıcı hesaba bağlandı): sadece sahiplik bilgisini güncelle
    S.ownerGuest = user.isGuest;
    if (!user.isGuest && S.profile && !S.profile.name && user.name) S.profile.name = user.name.split(' ')[0];
    save();
    render();
    return;
  }
  ui.loadingUser = true; ui.loadingUid = user.uid; render();
  let remote = null, settings = null;
  try { ({ data: remote, settings } = await Cloud.loadUserData(user.uid)); } catch { /* çevrimdışı: önbellek kullanılır */ }
  const cache = S;
  const cacheUsable = !!cache.profile && (cache.owner === user.uid || !cache.owner || cache.ownerGuest);
  if (remote && !(cache.owner === user.uid && (cache.rev || 0) > (remote.rev || 0))) {
    S = hydrate(remote);
  } else if (cacheUsable) {
    S = hydrate(cache);
  } else if (!remote) {
    S = blank();
  }
  S.owner = user.uid; S.ownerGuest = user.isGuest;
  if (settings?.keys && syncKeysOn()) for (const [p, k] of Object.entries(settings.keys)) if (k && AI.PROVIDERS[p]) AI.keys.set(p, k);
  if (!user.isGuest && S.profile && !S.profile.name && user.name) S.profile.name = user.name.split(' ')[0];
  ui.loadedUid = user.uid;
  ui.loadingUser = false; ui.loadingUid = null;
  if (S.profile) { save(); refreshStreak(); }
  else persistLocal();
  // Önceden yerel saklanan anahtarlar bulutta yoksa yükle
  if (syncKeysOn() && !settings?.keys) {
    const keys = {}; for (const p of Object.keys(AI.PROVIDERS)) { const k = AI.keys.get(p); if (k) keys[p] = k; }
    if (Object.keys(keys).length) Cloud.saveSettings({ keys });
  }
  render();
  loadMotivation();
  prefetchNext(2500);
}

let queuedRemote = null;
function applyRemote(d) {
  if (!d || (d.rev || 0) <= (S.rev || 0)) return;
  // Ders/sohbet sırasında gelirse bitince uygula (kaybolmasın)
  if (ui.lesson || ui.chat) { queuedRemote = d; return; }
  queuedRemote = null;
  const owner = S.owner, ownerGuest = S.ownerGuest;
  S = hydrate(d); S.owner = owner; S.ownerGuest = ownerGuest;
  persistLocal();
  render();
}
// Başka bir cihazdan gelen güncelleme
const onRemote = d => applyRemote(d);

// =====================================================================
// ONBOARDING
// =====================================================================
const STEPS = ['welcome', 'target', 'goal', 'skills', 'level', 'daily', 'ai', 'generating', 'preview'];

function newDraft() {
  const n = Cloud.state.user?.name?.split(' ')[0] || '';
  return { name: n, appLanguage: getLang(), targets: [], levels: {}, goal: null, goalDetails: '', skills: [], dailyMinutes: 10, plan: null, planError: null };
}

function profileFromDraft(d) {
  const codes = d.targets.length ? d.targets : [D.APP_LANGS[d.appLanguage].targets[0]];
  const languages = codes.map(code => ({ code, level: d.levels[code] || 'beginner' }));
  return { name: d.name.trim(), appLanguage: d.appLanguage, target: codes[0], languages, goal: d.goal || 'personal',
    goalDetails: d.goalDetails, skills: D.SKILL_ORDER.filter(s => d.skills.includes(s)), level: languages[0].level, dailyMinutes: d.dailyMinutes,
    translit: 'both', aiProvider: ui.aiForm.provider, aiModel: ui.aiForm.model };
}

function newAIForm(provider = 'claude', model) {
  return { provider, model: model || AI.PROVIDERS[provider].model, key: AI.keys.get(provider), testing: false, testMsg: null, testOk: false, reveal: false };
}

function canContinue() {
  const d = ui.draft;
  switch (STEPS[ui.step]) {
    case 'target': return d.targets.length > 0;
    case 'goal': return !!d.goal;
    case 'skills': return d.skills.length > 0;
    case 'level': return d.targets.every(c => d.levels[c]);
    default: return true;
  }
}

const option = ({ act, attrs = '', on = false, lead = '', title, sub = '', trail = '' }) => `
  <button class="option ${on ? 'on' : ''}" data-act="${act}" ${attrs}>${lead}<span class="grow"><b>${title}</b>${sub ? `<small>${sub}</small>` : ''}</span>${trail || `<span class="radio">${on ? I('check', 16) : ''}</span>`}</button>`;

function renderOnboarding() {
  if (!ui.draft) ui.draft = newDraft();
  if (!ui.aiForm) ui.aiForm = newAIForm();
  const step = STEPS[ui.step];
  const d = ui.draft;
  const header = !['welcome', 'generating', 'preview'].includes(step)
    ? `<div class="ob-head"><button class="round-btn bar-btn" data-act="obBack" aria-label="${T('Geri', 'Back')}">${I('back', 20)}</button><span class="step-count">${T(`Adım ${ui.step} / 6`, `Step ${ui.step} of 6`)}</span><span class="spacer44"></span></div>` : '';
  const HERO = { target: 'globe', goal: 'target', skills: 'sparkles', level: 'chart', daily: 'clock', ai: 'key' };
  const title = (t, sub) => `<div class="ob-title"><span class="accent">${I(HERO[step] || 'sparkles', 34)}</span><h1 class="title1">${t}</h1>${sub ? `<p class="secondary lead">${sub}</p>` : ''}</div>`;
  let body = '';

  switch (step) {
    case 'welcome':
      body = `<div class="welcome">${glyph(88)}
        <h1 class="display">${d.name ? T(`Merhaba ${esc(d.name)}`, `Hi ${esc(d.name)}`) : T('Hoş geldin', 'Welcome')}</h1>
        <p class="secondary lead center">${T('Birkaç soruyla sana özel bir öğrenme planı hazırlayalım.', "A few questions and we'll build a learning plan just for you.")}</p></div>
        <div class="section-label">${T('Uygulama dili', 'App language')}</div>
        <div class="seg">${Object.entries(D.APP_LANGS).map(([k, l]) => `<button class="${d.appLanguage === k ? 'on' : ''}" data-act="obLang" data-v="${k}">${l.flag} ${l.native}</button>`).join('')}</div>
        <div class="section-label">${T('Sana nasıl hitap edelim?', 'What should we call you?')}</div>
        <input class="input" data-input="draftName" value="${esc(d.name)}" placeholder="${T('Adın (isteğe bağlı)', 'Your name (optional)')}" autocomplete="given-name">`;
      break;
    case 'target':
      body = title(T('Hangi Dilleri Öğrenmek İstiyorsun?', 'Which Languages Do You Want to Learn?'), T('Birden fazla seçebilirsin. İlk seçtiğinle başlarsın; diğerlerine istediğin an geçersin.', 'Pick one or more. You start with the first; switch to the others anytime.')) + `<div class="list grouped">` +
        D.APP_LANGS[d.appLanguage].targets.map(k => { const t = D.TARGETS[k]; const i = d.targets.indexOf(k); const on = i >= 0;
          return option({ act: 'obTarget', attrs: `data-v="${k}" role="checkbox" aria-checked="${on}"`, on,
          lead: `<span class="flag">${t.flag}</span>`, title: t.name(), sub: `${t.native} · ${t.hello}${t.script ? ` · ${T('Latin harfleriyle de gösterilir', 'also shown in Latin letters')}` : ''}`,
          trail: `<span class="checkbox ${on ? 'num' : ''}">${on ? (d.targets.length > 1 ? i + 1 : I('check', 16)) : ''}</span>` }); }).join('') + `</div>`;
      break;
    case 'goal': {
      const tn = d.targets.map(c => D.TARGETS[c].name()).join(', ');
      body = title(T(`${tn} Öğrenmek İstemenin Sebebi Ne?`, `Why Do You Want to Learn ${tn}?`), T('Programının tamamı bu cevaba göre şekillenecek.', 'Your whole program is shaped by this answer.')) +
        `<div class="tiles">${Object.entries(D.GOALS).map(([k, g]) => `
          <button class="tile ${d.goal === k ? 'on' : ''}" data-act="obSet" data-k="goal" data-v="${k}">
            <span class="tile-ic">${I(GOAL_ICON[k], 22)}</span><b>${g.title()}</b><small>${g.sub()}</small></button>`).join('')}</div>` +
        (d.goal ? `<div class="section-label">${T('Biraz daha anlat (isteğe bağlı)', 'Tell us more (optional)')}</div>
          <textarea class="input" rows="3" data-input="draftDetails" placeholder="${T("Ör. Haziran'da Roma'ya gidiyorum, restoranlarda rahat konuşmak istiyorum", 'e.g. Going to Rome in June, want to chat easily in restaurants')}">${esc(d.goalDetails)}</textarea>` : '');
      break;
    }
    case 'skills':
      body = title(T('Neye Odaklanalım?', 'What Should We Focus On?'), T('Birden fazla seçebilirsin.', 'Pick as many as you like.')) + `<div class="list grouped">` +
        D.SKILL_ORDER.map(k => { const s = D.SKILLS[k]; const on = d.skills.includes(k);
          return option({ act: 'obSkill', attrs: `data-v="${k}"`, on, lead: skillBadge(k, 40), title: s.title(), sub: s.sub(), trail: `<span class="checkbox">${on ? I('check', 16) : ''}</span>` }); }).join('') +
        `</div><button class="link center-block" data-act="obAllSkills">${T('Hepsini seç', 'Select all')}</button>`;
      break;
    case 'level': {
      if (d.targets.length <= 1) {
        const c = d.targets[0];
        const tn = c ? D.TARGETS[c].name() : '';
        body = title(T(`${tn} Seviyen Nedir?`, `What's Your ${tn} Level?`)) + `<div class="list grouped">` +
          Object.entries(D.LEVELS).map(([k, l]) => option({ act: 'obLevel', attrs: `data-c="${c}" data-v="${k}"`, on: d.levels[c] === k, lead: `<span class="cefr">${l.cefr}</span>`, title: l.title() })).join('') + `</div>`;
      } else {
        body = title(T('Seviyelerin Nedir?', "What Are Your Levels?"), T('Her dil için ayrı seç. A0 = hiç bilmiyorum.', 'Choose one for each language. A0 = none at all.')) +
          d.targets.map(c => `<div class="section-label">${D.TARGETS[c].flag} ${D.TARGETS[c].name()}</div>
            <div class="seg cefr-seg" role="radiogroup">${Object.entries(D.LEVELS).map(([k, l]) => `<button class="${d.levels[c] === k ? 'on' : ''}" role="radio" aria-checked="${d.levels[c] === k}" aria-label="${l.cefr} · ${esc(l.title())}" data-act="obLevel" data-c="${c}" data-v="${k}">${l.cefr}</button>`).join('')}</div>
            <p class="footnote">${d.levels[c] ? esc(D.LEVELS[d.levels[c]].title()) : '&nbsp;'}</p>`).join('');
      }
      break;
    }
    case 'daily':
      body = title(T('Günlük Hedefin', 'Your Daily Goal'), T('Her gün en az bir ders ve bu kadar dakika — serin böyle devam eder.', 'At least one lesson and this many minutes a day keeps your streak alive.')) + `<div class="list grouped">` +
        D.DAILY_OPTIONS.map(o => option({ act: 'obDaily', attrs: `data-v="${o.min}"`, on: d.dailyMinutes === o.min, lead: `<span class="minutes"><b>${o.min}</b><small>${T('dk', 'min')}</small></span>`, title: T(o.tr, o.en) })).join('') + `</div>`;
      break;
    case 'ai':
      body = title(T('Yapay Zekânı Bağla', 'Connect Your AI'), T('Plan, dersler, sohbet partneri ve geri bildirimler kendi API anahtarınla çalışır.', 'Your plan, lessons, conversation partner and feedback run on your own API key.')) + renderAIForm();
      break;
    case 'generating':
      body = `<div class="generating"><div class="orb"><span>${d.targets[0] ? D.TARGETS[d.targets[0]].flag : ''}</span></div>
        <h2 class="title2">${T('Kişisel planın hazırlanıyor', 'Building your personal plan')}</h2>
        <p class="secondary" id="genTip">${T('Amacını analiz ediyorum…', 'Analyzing your goal…')}</p>
        <div class="load-wrap">${loadBar('plan', 12)}<span class="loadpct tertiary num">%4</span></div>${WAIT_GAME}</div>`;
      break;
    case 'preview': {
      const pl = d.plan;
      body = `<div class="eyebrow accent">${I('sparkles', 16)} ${T('PLANIN HAZIR', 'YOUR PLAN IS READY')}</div><h1 class="large-title">${esc(pl.title)}</h1><p class="secondary lead">${esc(pl.summary)}</p>
        ${d.planError ? `<div class="notice warn">${T('Yapay zekâya ulaşılamadı, temel bir plan oluşturuldu:', "Couldn't reach the AI, so a basic plan was created:")} ${esc(d.planError)}</div>` : ''}
        ${pl.weeklyFocus?.length ? `<div class="card"><h3 class="headline">${T('Yakında yapabileceklerin', "What you'll soon be able to do")}</h3>${pl.weeklyFocus.map(f => `<div class="check-row">${I('check', 18)}<span>${esc(f)}</span></div>`).join('')}</div>` : ''}
        ${pl.units.map((u, i) => `<div class="card"><div class="eyebrow">${T(`ÜNİTE ${i + 1}`, `UNIT ${i + 1}`)}</div><h3 class="headline">${esc(u.title)}</h3>
          ${u.description ? `<p class="secondary sm">${esc(u.description)}</p>` : ''}
          <div class="mini-list">${u.lessons.map(l => `<div class="mini-row">${skillBadge(l.skill, 26)}<span class="grow">${esc(l.title)}</span><span class="tertiary sm">${minutesLabel(l.estimatedMinutes)}</span></div>`).join('')}</div></div>`).join('')}`;
      break;
    }
  }

  const footerText = { welcome: T('Başlayalım', "Let's Begin"), ai: ui.aiForm.key ? T('Planımı Oluştur', 'Create My Plan') : T('Şimdilik Atla', 'Skip for Now'),
    preview: T('Öğrenmeye Başla', 'Start Learning') }[step] || T('Devam', 'Continue');
  const footer = step === 'generating' ? '' : glassDock(`<button class="btn-tint wide" data-act="obNext" ${canContinue() ? '' : 'disabled'}>${footerText}</button>`);
  return `<div class="screen onboarding">${header}<div class="ob-body">${body}</div>${footer}</div>`;
}

async function runGeneration() {
  const tips = [T('Seviyene uygun konuları seçiyorum…', 'Picking topics for your level…'), T('Becerilerine göre dersleri dağıtıyorum…', 'Distributing lessons across your skills…'),
    T('Gerçek hayattan senaryolar ekliyorum…', 'Adding real-life scenarios…'), T('Son rötuşlar…', 'Final touches…')];
  let i = 0;
  const timer = setInterval(() => { const el = document.getElementById('genTip'); if (el && i < tips.length) el.textContent = tips[i++]; }, 2000);
  const prof = profileFromDraft(ui.draft);
  try {
    ui.draft.plan = await AI.generatePlan(prof);
    ui.draft.planError = null;
  } catch (e) {
    ui.draft.plan = D.fallbackPlan(prof);
    ui.draft.planError = e.message;
  }
  clearInterval(timer);
  clearBar('plan');
  sfx('ready');
  ui.step = STEPS.indexOf('preview');
  render();
}

// =====================================================================
// Yapay zekâ ayar formu (onboarding + ayarlar)
// =====================================================================
const PROVIDER_TINT = { claude: '#D97757', openai: '#10A37F', gemini: '#4F7DF3' };
function renderAIForm() {
  const f = ui.aiForm;
  const pr = AI.PROVIDERS[f.provider];
  return `<div class="ai-form">
    <div class="seg provider">${Object.entries(AI.PROVIDERS).map(([k, v]) => `
      <button class="${f.provider === k ? 'on' : ''}" data-act="aiProvider" data-v="${k}"><i class="dot" style="background:${PROVIDER_TINT[k]}"></i>${v.name}</button>`).join('')}</div>
    <div class="list-card form-group">
      <label class="field-row"><span>${T('Model', 'Model')}</span><input class="mono" list="models" data-input="aiModel" value="${esc(f.model)}" placeholder="${pr.model}" autocapitalize="off" spellcheck="false"></label>
      <datalist id="models">${pr.models.map(m => `<option value="${m}">`).join('')}</datalist>
      <label class="field-row"><span>${T('Anahtar', 'Key')}</span><input class="mono" type="${f.reveal ? 'text' : 'password'}" autocomplete="off" data-input="aiKey" value="${esc(f.key)}" placeholder="${pr.placeholder}" autocapitalize="off" spellcheck="false">
        <button class="icon-plain" data-act="aiReveal" aria-label="${T('Anahtarı göster', 'Show key')}">${I(f.reveal ? 'eyeOff' : 'eye', 20)}</button></label>
    </div>
    <div class="row-between">
      <a class="link sm" href="${pr.keyUrl}" target="_blank" rel="noopener">${T(`${pr.company} anahtarı al`, `Get a ${pr.company} key`)} ${I('chevron', 14)}</a>
      <button class="btn-gray small" data-act="aiTest" ${f.key && !f.testing ? '' : 'disabled'}>${f.testing ? '<span class="spinner"></span>' : I('bolt', 16)} ${T('Test et', 'Test')}</button>
    </div>
    ${f.testMsg ? `<p class="${f.testOk ? 'form-info' : 'form-error'}">${esc(plain(f.testMsg))}</p>` : ''}
    <p class="footnote">${syncKeysOn() && cloudOn
      ? T(`Anahtarın bu cihazda ve yalnızca senin erişebildiğin hesap alanında saklanır; sadece ${pr.company}'e istek gönderirken kullanılır. Ayarlar'dan bulutta saklamayı kapatabilirsin.`, `Your key is stored on this device and in a private area of your account only you can read; it's only sent to ${pr.company}. You can turn off cloud storage in Settings.`)
      : T(`Anahtarın yalnızca bu cihazda saklanır ve sadece ${pr.company}'e istek gönderirken kullanılır.`, `Your key is stored only on this device and only sent to ${pr.company}.`)}</p>
  </div>`;
}

// =====================================================================
// ANA SAYFA
// =====================================================================
function greeting() {
  const h = new Date().getHours();
  const n = S.profile.name ? `, ${S.profile.name}` : '';
  if (h >= 5 && h < 12) return T(`Günaydın${n}`, `Good morning${n}`);
  if (h >= 12 && h < 18) return T(`İyi günler${n}`, `Good afternoon${n}`);
  return T(`İyi akşamlar${n}`, `Good evening${n}`);
}

function avatar(size = 36) {
  const u = Cloud.state.user;
  const name = S.profile?.name || u?.name || u?.email || '';
  const initial = name ? esc(name.trim().split(/[\s@.]+/).filter(Boolean).slice(0, 2).map(w => w[0].toLocaleUpperCase()).join('')) : I('person', Math.round(size * 0.5));
  if (u?.photo) return `<span class="avatar" style="--s:${size}px"><img src="${esc(u.photo)}" alt="" referrerpolicy="no-referrer"></span>`;
  return `<span class="avatar" style="--s:${size}px">${initial}</span>`;
}

// İmza öğesi: Bugün halkası. Günlük hedefe doğru ilerleme, becerilerin renginde dilimlere bölünür;
// ortada günlük seri (SF Pro Rounded karşılığı). Stitch tasarım sistemi › Signature.
function todayRing(size = 176) {
  const r = 72, C = 2 * Math.PI * r, d = today(), sk = d.sk || {};
  const frac = goalMet() ? 1 : Math.min(1, d.seconds / (goalMinutes() * 60));
  const total = D.SKILL_ORDER.reduce((a, k) => a + (sk[k] || 0), 0);
  const parts = total ? D.SKILL_ORDER.filter(k => sk[k]).map(k => [D.SKILLS[k].color, sk[k] / total]) : d.seconds ? [['var(--accent-fill)', 1]] : [];
  let off = 0;
  const segs = parts.map(([c, share]) => {
    const len = frac * C * share, dash = Math.max(0.01, len - (parts.length > 1 || frac >= 1 ? 22 : 0));
    const el = `<circle cx="90" cy="90" r="${r}" fill="none" stroke="${c}" stroke-width="16" stroke-linecap="round" stroke-dasharray="${dash} ${C}" stroke-dashoffset="${-off}"/>`;
    off += len; return el;
  }).join('');
  const label = T(`Bugün hedefin %${Math.round(frac * 100)} tamamlandı, ${currentStreak()} günlük seri`, `Today's goal ${Math.round(frac * 100)}% complete, ${currentStreak()}-day streak`);
  return `<div class="today-ring" style="--s:${size}px" role="img" aria-label="${label}">
    <svg viewBox="0 0 180 180" width="${size}" height="${size}"><g transform="rotate(-90 90 90)"><circle cx="90" cy="90" r="${r}" fill="none" class="ring-bg" stroke-width="16"/>${segs}</g></svg>
    <div class="ring-center"><b class="metric">${currentStreak()}</b><small>${T('Günlük Seri', 'Day Streak')}</small></div></div>`;
}
const SKILL_SHORT = { speaking: () => T('Konuşma', 'Speak'), writing: () => T('Yazma', 'Write'), reading: () => T('Okuma', 'Read'), grammar: () => T('Gramer', 'Grammar') };
const skillTile = (k, size = 44) => `<span class="skill-tile" style="--c:${D.SKILLS[k].color};--s:${size}px" aria-hidden="true">${I(SKILL_ICON[k], Math.round(size * 0.46))}</span>`;
const langChip = () => {
  const p = S.profile;
  const menu = ui.langMenu ? `<div class="glass lang-menu" role="menu">${p.languages.map(l => `<button role="menuitemradio" aria-checked="${l.code === p.target}" data-act="switchLang" data-v="${l.code}">
      <span class="flag">${D.TARGETS[l.code].flag}</span><span class="grow">${D.TARGETS[l.code].name()}</span><small>${D.LEVELS[l.level].cefr}</small>${l.code === p.target ? I('check', 16, 'accent') : ''}</button>`).join('')}
      <button role="menuitem" data-act="editLangs"><span class="flag">${I('plus', 16)}</span><span class="grow">${T('Dil Ekle veya Düzenle', 'Add or Edit Languages')}</span></button></div>` : '';
  return `<div class="lang-chip-wrap"><button class="glass chip-glass" data-act="langMenu" aria-haspopup="menu" aria-expanded="${!!ui.langMenu}" aria-label="${T('Dil ve seviye', 'Language and level')}: ${target().name()} ${D.LEVELS[p.level].cefr}">
  <b>${target().flag} ${(p.target || 'en').toUpperCase()}</b><small>${D.LEVELS[p.level].cefr}</small>${p.languages.length > 1 ? I('chevronDown', 12) : ''}</button>${menu}</div>`;
};

function lessonRow(l, nextId, big = false) {
  const current = l.id === nextId, locked = !l.completed && !current;
  const trail = l.completed ? `<span class="done-mark" aria-label="${T('Tamamlandı', 'Completed')}">${I('check', 20)}</span>`
    : current ? I('chevron', 16, 'tertiary') : `<span class="tertiary" aria-label="${T('Kilitli', 'Locked')}">${I('lock', 16)}</span>`;
  return `<button class="row ${locked ? 'locked' : ''} ${big ? 'big' : ''}" data-act="${locked ? 'lockedNode' : 'startLesson'}" data-id="${l.id}">
    ${skillTile(l.skill, big ? 44 : 36)}<span class="grow"><b>${esc(l.title)}</b><small>${D.SKILLS[l.skill].title()} · ${minutesLabel(l.estimatedMinutes)}</small></span>${trail}</button>`;
}

function renderHome() {
  const next = nextLesson();
  const units = S.plan?.units || [];
  const curUnit = Math.max(0, units.findIndex(u => u.lessons.some(l => !l.completed)));
  const sel = ui.unit != null && units[ui.unit] ? ui.unit : curUnit;
  const date = new Intl.DateTimeFormat(locale(), { weekday: 'long', day: 'numeric', month: 'short' }).format(new Date());
  const startBtn = cls => next
    ? `<button class="btn-tint ${cls}" data-act="startLesson" data-id="${next.id}">${I('play', 14)} ${T('Derse Başla', 'Start Lesson')}</button>`
    : S.plan ? `<button class="btn-tint ${cls}" data-act="extendPlan" ${ui.busy.extend ? 'disabled' : ''}>${ui.busy.extend ? '<span class="spinner"></span>' : I('sparkles', 16)} ${T('Planını Uzat', 'Extend Your Plan')}</button>` : '';

  const head = `<header class="page-head"><div><div class="eyebrow caps">${esc(date)}</div><h1 class="large-title">${T('Bugün', 'Today')}</h1></div>
    <div class="head-actions">${startBtn('desk-only')}${langChip()}</div></header>`;

  const goal = `<article class="card goal-card"><div class="row-between w100"><h2 class="headline">${T('Günlük Hedef', 'Daily Goal')}</h2>
      <span class="secondary sub num">${T(`${minutesToday()} / ${goalMinutes()} dk`, `${minutesToday()} of ${goalMinutes()} min`)}</span></div>
    ${todayRing()}
    <div class="legend">${D.SKILL_ORDER.map(k => `<span><i style="background:${D.SKILLS[k].color}"></i>${SKILL_SHORT[k]()}</span>`).join('')}</div></article>`;

  const guestNote = Cloud.state.user?.isGuest && P().lessonsCompleted >= 1 && !sessionStorage.getItem('lp-hide-guest')
    ? `<section class="card banner"><span class="banner-ic">${I('cloud', 20)}</span><div class="grow"><b>${T('İlerlemeni Kaydet', 'Save Your Progress')}</b><small>${T('Hesap oluştur, her cihazda kaldığın yerden devam et.', 'Create an account and continue on any device.')}</small></div>
      <button class="btn-tint small" data-act="openAuthSheet">${T('Kaydet', 'Save')}</button><button class="icon-plain" data-act="hideGuest" aria-label="${T('Kapat', 'Close')}">${I('x', 16)}</button></section>` : '';

  const nextCard = next ? `<section class="group"><h2 class="group-title">${T('Sıradaki Ders', 'Next Lesson')}</h2>
    <div class="list-card">${lessonRow(next, next.id, true)}</div></section>`
    : ui.busy.regen ? `<section class="card empty"><b>${T(`${target().name()} planın hazırlanıyor…`, `Building your ${target().name()} plan…`)}</b>
      <p class="secondary sub">${T('Seviyene göre, en baştan öğreterek ilerleyen bir plan.', 'A plan matched to your level that teaches from the ground up.')}</p>
      <div class="load-wrap w100">${loadBar('regen', 12)}<span class="loadpct tertiary num">%4</span></div></section>`
    : S.plan ? `<section class="card empty"><span class="accent">${I('trophy', 28)}</span><b>${T('Planı bitirdin.', 'You finished the plan.')}</b>
      <p class="secondary sub">${T('Öğrendiklerine ve hatalarına göre yeni üniteler oluşturalım.', "Let's create new units based on what you learned and your mistakes.")}</p></section>`
    : `<section class="card empty"><span class="accent">${I('info', 28)}</span><b>${T('Henüz ders yok.', 'No lessons yet.')}</b>
      <p class="secondary sub">${T('Seviyeni ve günlük hedefini seç, bugünün planını hazırlayalım.', "Choose your level and daily goal to generate today's plan.")}</p>
      <button class="link" data-act="regenPlan">${T('Planını Oluştur', 'Build Your Plan')}</button></section>`;

  const u = units[sel];
  const plan = u ? `<section class="group"><div class="row-between"><h2 class="group-title">${sel === curUnit ? T('Günlük Plan', 'Daily Plan') : esc(u.title)}</h2>
      <span class="tertiary sub num">${u.lessons.filter(l => l.completed).length}/${u.lessons.length}</span></div>
    <div class="list-card">${u.lessons.map(l => lessonRow(l, next?.id)).join('')}</div></section>` : '';

  const path = units.length > 1 ? `<section class="group"><h2 class="group-title">${T('Yol Haritası', 'Your Path')}</h2><div class="list-card">${units.map((x, i) => {
    const done = x.lessons.filter(l => l.completed).length;
    return `<button class="row ${i === sel ? 'sel' : ''}" data-act="pickUnit" data-v="${i}" aria-pressed="${i === sel}"><span class="unit-ring">${ring(done / Math.max(1, x.lessons.length), 36, 4)}<span>${i + 1}</span></span>
      <span class="grow"><b>${esc(x.title)}</b><small>${T(`Ünite ${i + 1}`, `Unit ${i + 1}`)} · ${done}/${x.lessons.length}</small></span>${i === sel ? `<span class="accent">${I('check', 18)}</span>` : ''}</button>`; }).join('')}</div></section>` : '';

  const remaining = allLessons().filter(l => !l.completed).length;
  const extend = S.plan && next && remaining <= 3
    ? `<button class="btn-gray" data-act="extendPlan" ${ui.busy.extend ? 'disabled' : ''}>${ui.busy.extend ? '<span class="spinner"></span>' : I('plus', 18)} ${ui.busy.extend ? T('Oluşturuluyor…', 'Creating…') : T('Planı Uzat (+2 Ünite)', 'Extend Plan (+2 Units)')}</button>` : '';

  return `${head}<div class="cols"><div class="col">${goal}${guestNote}${nextCard}</div><div class="col">${plan}${path}${extend}</div></div>${startBtn('fab mobile-only')}`;
}

// =====================================================================
// PRATİK
// =====================================================================
function renderPractice() {
  const p = S.profile;
  const row = (act, attrs, lead, title, sub = '') => `<button class="row" data-act="${act}" ${attrs}>${lead}<span class="grow"><b>${title}</b>${sub ? `<small>${sub}</small>` : ''}</span>${I('chevron', 16, 'tertiary')}</button>`;
  const emoji = e => `<span class="skill-tile emoji" style="--s:36px" aria-hidden="true">${e}</span>`;
  return `<header class="page-head"><h1 class="large-title">${T('Pratik', 'Practice')}</h1>${langChip()}</header>
    <div class="cols"><div class="col">
    <section class="group"><h2 class="group-title">${T('Eğitmen', 'Tutor')}</h2><div class="list-card">
      ${row('openChat', 'data-id="free"', `<span class="skill-tile" style="--c:var(--accent-fill);--s:44px" aria-hidden="true">${I('chatFill', 20)}</span>`, T('Serbest Sohbet', 'Free Conversation'),
        T(`İstediğin konuda ${target().name()} konuş, hatalarını anında düzeltsin.`, `Talk about anything in ${target().name()} with instant corrections.`))}</div></section>
    <section class="group"><h2 class="group-title">${T('Senaryolar', 'Scenarios')}</h2><div class="list-card">
      ${D.scenarios(p.goal).map(s => row('openChat', `data-id="${s.id}"`, emoji(s.emoji), esc(s.title), T('Rol yapma', 'Roleplay'))).join('')}</div></section>
    </div><div class="col">
    <section class="group"><h2 class="group-title">${T('Hızlı Antrenman', 'Quick Workout')}</h2><div class="list-card">
      ${D.SKILL_ORDER.map(k => row('quick', `data-v="${k}"`, skillTile(k, 36), D.SKILLS[k].title(), D.SKILLS[k].sub())).join('')}</div></section>
    ${P().recentMistakes.length ? `<section class="group"><h2 class="group-title">${T('Tekrar', 'Review')}</h2><div class="list-card">
      ${row('review', '', `<span class="skill-tile" style="--c:#b25000;--s:36px" aria-hidden="true">${I('refresh', 17)}</span>`, T(`${P().recentMistakes.length} Hatanı Tekrar Et`, `Review ${P().recentMistakes.length} Mistakes`), T('Zayıf noktalarına özel yeni alıştırmalar', 'Fresh exercises for your weak spots'))}</div></section>` : ''}
    </div></div>`;
}

function quickSpec(skill) {
  return { id: D.uid(), title: T(`Hızlı ${D.SKILLS[skill].title()} pratiği`, `Quick ${D.SKILLS[skill].title()} practice`), skill,
    topic: `Quick ${skill} practice with fresh, varied content tied to the learner's goal (${S.profile.goal}).`, objectives: [],
    estimatedMinutes: Math.max(5, Math.floor(S.profile.dailyMinutes / 2)), isAdHoc: true };
}
function reviewSpec() {
  const sk = S.profile.skills.includes('grammar') ? 'grammar' : S.profile.skills[0] || 'grammar';
  return { id: D.uid(), title: T('Hatalarını tekrar et', 'Review your mistakes'), skill: sk,
    topic: "Targeted review of the learner's recent mistakes. Re-practise each of these with new examples: " + P().recentMistakes.slice(0, 12).join(' | '),
    objectives: [], estimatedMinutes: Math.max(5, Math.floor(S.profile.dailyMinutes / 2)), isAdHoc: true };
}

// =====================================================================
// İLERLEME
// =====================================================================
function renderStats() {
  const xp = P().totalXP, lvl = D.levelFor(xp);
  const days = [];
  const fmt = new Intl.DateTimeFormat(locale(), { weekday: 'narrow' });
  const skillSec = {};
  for (let i = 6; i >= 0; i--) {
    const d = new Date(); d.setDate(d.getDate() - i);
    const log = P().days[dayKey(d)] || { xp: 0, seconds: 0 };
    for (const [k, v] of Object.entries(log.sk || {})) skillSec[k] = (skillSec[k] || 0) + v;
    days.push({ label: fmt.format(d), min: Math.round(log.seconds / 60), today: i === 0, date: d });
  }
  const totalMin = days.reduce((a, d) => a + d.min, 0), max = Math.max(5, ...days.map(d => d.min));
  const range = new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short' });
  const stat = (label, value) => `<div class="card stat"><small>${label}</small><b class="num">${value}</b></div>`;
  const acc = k => { const s = allLessons().filter(l => l.skill === k && l.bestScore != null); return s.length ? Math.round(s.reduce((a, l) => a + l.bestScore, 0) / s.length) : null; };
  const rel = new Intl.RelativeTimeFormat(locale(), { numeric: 'auto' });
  const ago = t => { const m = Math.round((t - Date.now()) / 60000); if (m > -60) return rel.format(m, 'minute'); const h = Math.round(m / 60); if (h > -24) return rel.format(h, 'hour'); return rel.format(Math.round(h / 24), 'day'); };
  const history = (P().history || []).slice(0, 8);

  const chart = `<article class="card"><div class="row-between"><div><h2 class="headline">${T('Haftalık Dakika', 'Weekly Minutes')}</h2>
      <p class="secondary sub num">${T(`${totalMin} dk toplam · ${Math.round(totalMin / 7)} dk ortalama`, `${totalMin} min total · ${Math.round(totalMin / 7)} min avg`)}</p></div>
      <span class="accent sub strong">${range.format(days[0].date)} – ${range.format(days[6].date)}</span></div>
    <div class="chart" role="img" aria-label="${days.map(d => `${d.label}: ${minutesLabel(d.min)}`).join(', ')}">${days.map(d => `<div class="col"><div class="bar ${d.min ? '' : 'zero'}" style="height:${d.min ? (d.min / max) * 104 + 4 : 4}px"></div><small class="${d.today ? 'strong' : ''}">${d.label}</small></div>`).join('')}</div></article>`;

  const skills = `<section class="group"><h2 class="group-title">${T('Beceriler', 'Skills')}</h2><div class="list-card">${D.SKILL_ORDER.map(k => {
    const a = acc(k), c = D.SKILLS[k].color;
    return `<div class="row static"><span class="mini-ring">${ring((a ?? 0) / 100, 30, 4, c, c)}</span><span class="grow"><b>${D.SKILLS[k].title()}</b><small>${T(`Bu hafta ${minutesLabel(Math.round((skillSec[k] || 0) / 60))}`, `${minutesLabel(Math.round((skillSec[k] || 0) / 60))} this week`)}</small></span>
      <span class="num" aria-label="${T('Doğruluk', 'Accuracy')}">${a == null ? '—' : T('%' + a, a + '%')}</span></div>`; }).join('')}</div></section>`;

  return `<header class="page-head"><h1 class="large-title">${T('İlerleme', 'Progress')}</h1></header>
    <div class="cols"><div class="col">${chart}
    <div class="stats">${stat(T('Seri', 'Streak'), T(`${currentStreak()} g`, `${currentStreak()}d`))}${stat(T('Toplam XP', 'Total XP'), xp.toLocaleString(locale()))}${stat(T('Seviye', 'Level'), lvl)}</div>
    ${skills}</div><div class="col">
    ${history.length ? `<section class="group"><h2 class="group-title">${T('Son Etkinlikler', 'Recent Activity')}</h2><div class="list-card">${history.map(h => `
      <div class="row static">${h.type === 'chat' ? `<span class="skill-tile" style="--c:var(--accent-fill);--s:36px">${I('chatFill', 17)}</span>` : skillTile(h.skill || 'grammar', 36)}
        <span class="grow"><b>${esc(h.title)}</b><small>${ago(h.at)}${h.score != null ? ` · ${T('%' + h.score, h.score + '%')}` : ''}</small></span><span class="tertiary sub num">+${h.xp} XP</span></div>`).join('')}</div></section>` : ''}
    <section class="group"><h2 class="group-title">${T('Mağaza', 'Shop')}</h2><div class="list-card"><div class="row static"><span class="skill-tile" style="--c:#2f6fdb;--s:36px">${I('snow', 17)}</span>
      <span class="grow"><b>${T(`Seri Dondurucu · ${P().streakFreezes}/3`, `Streak Freeze · ${P().streakFreezes}/3`)}</b><small>${T('Bir gün kaçırırsan serin korunur.', 'Protects your streak if you miss a day.')}</small></span>
      <button class="btn-gray small" data-act="buyFreeze" aria-label="${T('100 elmasla satın al', 'Buy for 100 gems')}">${I('gem', 15)} 100</button></div></div>
      <p class="footnote">${T(`${P().gems} elmasın var.`, `You have ${P().gems} gems.`)}</p></section>
    <section class="group"><h2 class="group-title">${T('Rozetler', 'Badges')}</h2>
    <div class="badges">${D.ACHIEVEMENTS.map(a => { const on = P().achievements.includes(a.id); return `
      <div class="badge ${on ? 'on' : ''}"><span class="medal">${on ? a.icon : I('lock', 18)}</span><b>${a.t()}</b><small>${a.d()}</small></div>`; }).join('')}</div></section></div></div>`;
}

// =====================================================================
// AYARLAR
// =====================================================================
function renderSettings() {
  const p = S.profile;
  const back = `<button class="back-link" data-act="settingsBack">${I('back', 20)} ${T('Ayarlar', 'Settings')}</button>`;
  if (ui.editing === 'ai') {
    return `${back}<h1 class="large-title">${T('Yapay Zekâ', 'AI')}</h1>${renderAIForm()}
      <button class="btn-tint wide" data-act="aiSave">${T('Kaydet', 'Save')}</button>`;
  }
  if (ui.editing === 'langs') {
    const langs = p.languages;
    const avail = D.APP_LANGS[p.appLanguage].targets.filter(c => !langs.some(l => l.code === c));
    const add = ui.addLang;
    return `${back}<h1 class="large-title">${T('Dillerim', 'My Languages')}</h1>
      <div class="list-card">${langs.map(l => { const t = D.TARGETS[l.code]; const on = l.code === p.target;
        return `<div class="row lang-row ${on ? 'sel' : ''}"><button class="grow row-btn" data-act="switchLang" data-v="${l.code}" aria-pressed="${on}"><span class="flag">${t.flag}</span>
          <span class="grow"><b>${t.name()}</b><small>${D.LEVELS[l.level].cefr} · ${D.LEVELS[l.level].title()}${S.plans[l.code] || on ? '' : ` · ${T('plan ilk açılışta hazırlanır', 'plan built on first open')}`}</small></span>${on ? `<span class="accent">${I('check', 20)}</span>` : ''}</button>
          ${on ? '' : `<button class="icon-plain" data-act="removeLang" data-v="${l.code}" aria-label="${T(`${t.name()} dilini kaldır`, `Remove ${t.name()}`)}">${I('minus', 18)}</button>`}</div>`; }).join('')}</div>
      <p class="footnote">${T('Bir dile dokunarak ona geç. Her dilin kendi planı ve seviyesi var; seri ve XP ortaktır.', 'Tap a language to switch to it. Each language has its own plan and level; streak and XP are shared.')}</p>
      ${avail.length ? `<div class="section-label">${T('Dil Ekle', 'Add a Language')}</div>
        <div class="list-card">${avail.map(c => `<button class="row" data-act="pickAddLang" data-v="${c}" aria-pressed="${add?.code === c}"><span class="flag">${D.TARGETS[c].flag}</span><span class="grow"><b>${D.TARGETS[c].name()}</b><small>${D.TARGETS[c].native}</small></span>${add?.code === c ? `<span class="accent">${I('check', 20)}</span>` : I('plus', 18, 'tertiary')}</button>`).join('')}</div>
        ${add?.code ? `<div class="section-label">${T(`${D.TARGETS[add.code].name()} seviyen`, `Your ${D.TARGETS[add.code].name()} level`)}</div>
          <div class="seg cefr-seg" role="radiogroup">${Object.entries(D.LEVELS).map(([k, l]) => `<button class="${add.level === k ? 'on' : ''}" role="radio" aria-checked="${add.level === k}" aria-label="${l.cefr} · ${esc(l.title())}" data-act="addLangLevel" data-v="${k}">${l.cefr}</button>`).join('')}</div>
          <p class="footnote">${esc(D.LEVELS[add.level].title())}</p>
          <button class="btn-tint wide" data-act="addLang">${T(`${D.TARGETS[add.code].name()} Ekle ve Başla`, `Add ${D.TARGETS[add.code].name()} and Start`)}</button>` : ''}` : ''}`;
  }
  if (ui.editing === 'learning') {
    const e = ui.editProfile;
    const opt = (v, cur, label) => `<option value="${v}" ${v === cur ? 'selected' : ''}>${esc(label)}</option>`;
    return `${back}<h1 class="large-title">${T('Dil ve Amaç', 'Language & Goal')}</h1>
      <div class="list-card form-group">
        <div class="field-row"><span>${T('Dil', 'Language')}</span><b class="reg">${D.TARGETS[e.target].flag} ${D.TARGETS[e.target].name()}</b></div>
        <label class="field-row"><span>${T('Seviye', 'Level')}</span><select data-input="ep:level">${Object.entries(D.LEVELS).map(([k, l]) => opt(k, e.level, `${l.cefr} · ${l.title()}`)).join('')}</select></label>
        <label class="field-row"><span>${T('Amaç', 'Goal')}</span><select data-input="ep:goal">${Object.entries(D.GOALS).map(([k, g]) => opt(k, e.goal, g.title())).join('')}</select></label>
      </div>
      <textarea class="input" rows="3" data-input="ep:goalDetails" placeholder="${T('Amacını kendi cümlelerinle anlat', 'Describe your goal in your own words')}">${esc(e.goalDetails)}</textarea>
      <div class="section-label">${T('Beceriler', 'Skills')}</div>
      <div class="list-card">${D.SKILL_ORDER.map(k => `<button class="row" data-act="epSkill" data-v="${k}" role="checkbox" aria-checked="${e.skills.includes(k)}">${skillTile(k, 30)}<span class="grow"><b>${D.SKILLS[k].title()}</b></span>${e.skills.includes(k) ? `<span class="accent">${I('check', 20)}</span>` : ''}</button>`).join('')}</div>
      <button class="btn-tint wide" data-act="epSave">${T('Kaydet ve Planımı Güncelle', 'Save and Update My Plan')}</button>
      <p class="footnote center">${T('Dil, amaç, seviye veya beceriler değişirse yapay zekâ sana yeni bir plan hazırlar.', 'If language, goal, level or skills change, the AI builds you a new plan.')}</p>`;
  }
  const key = AI.keys.get(p.aiProvider) || '';
  const u = Cloud.state.user;
  const nav = (act, label, value = '', cls = '') => `<button class="row ${cls}" data-act="${act}"><span class="grow"><b class="reg">${label}</b></span>${value ? `<span class="tertiary">${value}</span>` : ''}${I('chevron', 16, 'tertiary')}</button>`;
  const sync = Cloud.state.syncing ? T('Eşitleniyor…', 'Syncing…') : Cloud.state.error ? T('Eşitleme bekliyor', 'Sync pending')
    : Cloud.state.lastSync ? (Date.now() - Cloud.state.lastSync < 60000 ? T('Az önce eşitlendi', 'Synced just now') : T(`Eşitlendi · ${new Date(Cloud.state.lastSync).toLocaleTimeString(locale(), { hour: '2-digit', minute: '2-digit' })}`, `Synced · ${new Date(Cloud.state.lastSync).toLocaleTimeString(locale(), { hour: '2-digit', minute: '2-digit' })}`))
      : T('Bulutta', 'In the cloud');
  const name = esc(u && !u.isGuest ? (u.name || p.name || u.email || '') : (p.name || (cloudOn ? T('Misafir', 'Guest') : T('Sen', 'You'))));
  const via = { 'apple.com': T('Apple ile giriş yapıldı', 'Signed in with Apple'), 'google.com': T('Google ile giriş yapıldı', 'Signed in with Google'), password: esc(u?.email || '') };

  const account = !cloudOn
    ? `<div class="card profile">${avatar(48)}<div class="grow"><b>${name}</b><small>${T('Yerel mod · veriler bu tarayıcıda', 'Local mode · data in this browser')}</small></div></div>`
    : u?.isGuest || !u
      ? `<button class="card profile" data-act="openAuthSheet">${avatar(48)}<div class="grow"><b>${name}</b><small>${T('Misafir · ilerlemeni kaydetmek için giriş yap', 'Guest · sign in to save your progress')}</small></div>${I('chevron', 16, 'tertiary')}</button>`
      : `<div class="card profile">${avatar(48)}<div class="grow"><b>${name}</b><small>${via[u.provider] || providerLabel(u)}</small><small class="sync ${Cloud.state.error ? 'warn' : ''}">${sync}</small></div></div>`;

  const seg = (act, cur, items, cls = '') => `<div class="seg ${cls}" role="radiogroup">${items.map(([v, label]) => `<button class="${cur === v ? 'on' : ''}" role="radio" aria-checked="${cur === v}" data-act="${act}" data-v="${v}">${label}</button>`).join('')}</div>`;

  const learning = `<div class="section-label">${T('Öğrenme', 'Learning')}</div><div class="list-card">
      <div class="row static"><span class="grow"><b class="reg">${T('Uygulama Dili', 'App Language')}</b></span>${seg('setAppLang', p.appLanguage, Object.entries(D.APP_LANGS).map(([k, l]) => [k, l.native]), 'mini')}</div>
      ${nav('editLangs', T('Dillerim', 'My Languages'), p.languages.map(l => D.TARGETS[l.code].flag).join(' '))}
      ${nav('editLearning', T('Seviye', 'Level'), `${D.LEVELS[p.level].cefr} ${D.LEVELS[p.level].title()}`)}
      ${nav('editLearning', T('Amaç', 'Goal'), D.GOALS[p.goal].title())}
      ${p.languages.some(l => D.TARGETS[l.code].script) ? `<div class="row static col-row"><span class="grow"><b class="reg">${T('Latin Harfleri', 'Latin Letters')}</b><small>${T('Kiril alfabesini öğrenene kadar Rusça kelimeleri Latin harfleriyle de gör ve öyle yaz.', 'See Russian words in Latin letters too, and type them that way, until you learn Cyrillic.')}</small></span>
        ${seg('setTranslit', p.translit || 'both', [['both', T('İkisi', 'Both')], ['latin', T('Latin', 'Latin')], ['off', T('Kapalı', 'Off')]], 'mini')}</div>` : ''}
      <div class="row static"><span class="grow"><b class="reg">${T('Günlük Hedef', 'Daily Goal')}</b></span><span class="tertiary num">${minutesLabel(p.dailyMinutes)}</span>
        <span class="stepper"><button data-act="stepDaily" data-v="-5" ${p.dailyMinutes <= 5 ? 'disabled' : ''} aria-label="${T('Azalt', 'Decrease')}">${I('minus', 16)}</button><i></i><button data-act="stepDaily" data-v="5" ${p.dailyMinutes >= 60 ? 'disabled' : ''} aria-label="${T('Artır', 'Increase')}">${I('plus', 16)}</button></span></div>
      <button class="row" data-act="regenPlan" ${ui.busy.regen ? 'disabled' : ''}><span class="grow"><b class="reg accent">${T('Planı Yeniden Oluştur', 'Regenerate Plan')}</b></span>${ui.busy.regen ? '<span class="spinner"></span>' : ''}</button>
    </div>`;

  const appearance = `<div class="section-label">${T('Görünüm', 'Appearance')}</div><div class="card appearance">
      <small class="field-label">${T('Tema', 'Theme')}</small>${seg('setTheme', prefs.theme, [['system', T('Otomatik', 'Automatic')], ['light', T('Açık', 'Light')], ['dark', T('Koyu', 'Dark')]])}
      <small class="field-label">Liquid Glass</small>${seg('setGlass', prefs.glass, [['clear', T('Şeffaf', 'Clear')], ['regular', T('Normal', 'Regular')], ['tinted', T('Tonlu', 'Tinted')]])}
      <div class="glass-preview" id="glassPreview" aria-hidden="true"><div class="glass lens" id="glassBlob">${T('Camı Sürükle', 'Drag Glass')}</div></div>
      ${CAN_REFRACT ? `<button class="row inset" data-act="toggleRefract" role="switch" aria-checked="${prefs.refract}"><span class="grow"><b class="reg">${T('Kenar Kırılması', 'Edge Refraction')}</b><small>${T('Camın kenarında içeriği büker. Daha fazla pil kullanır.', 'Bends content at the glass edge. Uses more battery.')}</small></span><span class="switch ${prefs.refract ? 'on' : ''}"><i></i></span></button>` : ''}
      <button class="row inset" data-act="toggleSfx" role="switch" aria-checked="${sfxOn()}"><span class="grow"><b class="reg">${T('Ses Efektleri', 'Sound Effects')}</b><small>${T('Doğru, yanlış, ders bitti ve mikrofon sesleri.', 'Sounds for correct, wrong, lesson complete and the mic.')}</small></span><span class="switch ${sfxOn() ? 'on' : ''}"><i></i></span></button>
    </div><p class="footnote">${T('Cam yalnızca sekme çubuğu, gezinme düğmeleri, sayfalar ve ana düğmede kullanılır. “Şeffaflığı Azalt” veya “Kontrastı Artır” açıksa opak olur.', 'Glass appears only on the tab bar, navigation buttons, sheets and the primary button. With Reduce Transparency or Increase Contrast on, it turns opaque.')}</p>`;

  const ai = `<div class="section-label">${T('Yapay Zekâ ve Sistem', 'AI & System')}</div><div class="list-card">
      ${nav('editAI', T('Yapay Zekâ Sağlayıcı', 'AI Provider'), AI.PROVIDERS[p.aiProvider].name)}
      <button class="row" data-act="editAI"><span class="tertiary">${I('lock', 16)}</span><span class="grow"><b class="reg">${T('API Anahtarı', 'API Key')}</b></span><span class="tertiary mono-sm">${key ? '••••••••' + esc(key.slice(-4)) : `<span class="danger">${T('Eklenmedi', 'Not Added')}</span>`}</span>${I('chevron', 16, 'tertiary')}</button>
      <button class="row" data-act="toggleFast" role="switch" aria-checked="${AI.fastMode()}"><span class="grow"><b class="reg">${T('Hızlı Mod', 'Fast Mode')}</b><small>${T('Sohbet, değerlendirme ve hızlı antrenmanda en hızlı modeli kullanır.', 'Uses the fastest model for chat, grading and quick workouts.')}</small></span><span class="switch ${AI.fastMode() ? 'on' : ''}"><i></i></span></button>
      ${cloudOn && u && !u.isGuest ? `<button class="row" data-act="toggleSyncKeys" role="switch" aria-checked="${syncKeysOn()}"><span class="grow"><b class="reg">${T('Anahtarı Hesabımda Sakla', 'Keep Key in My Account')}</b></span><span class="switch ${syncKeysOn() ? 'on' : ''}"><i></i></span></button>` : ''}
      ${nav('exportData', T('İlerlemeyi Dışa Aktar', 'Export Progress'))}
      <label class="row"><span class="grow"><b class="reg">${T('İçe Aktar', 'Import')}</b></span><input type="file" accept="application/json" data-input="importData" hidden>${I('chevron', 16, 'tertiary')}</label>
      <div class="row static"><span class="grow"><b class="reg">${T('LinguaPath Hakkında', 'About LinguaPath')}</b><small>${T("Uygulama gibi kullan: Safari'de Paylaş → Ana Ekrana Ekle.", 'Use it like an app: in Safari, Share → Add to Home Screen.')}</small></span><span class="tertiary">${APP_VERSION}</span></div>
    </div>`;

  const danger = `<div class="list-card">
      ${cloudOn && u ? `<button class="row center-row" data-act="signOut"><b class="reg danger">${T('Çıkış Yap', 'Sign Out')}</b></button>` : ''}
      <button class="row center-row" data-act="resetAll"><b class="reg danger">${T('İlerlemeyi Sıfırla', 'Reset Progress')}</b></button>
      ${cloudOn && u && !u.isGuest ? `<button class="row center-row" data-act="deleteAccount"><b class="reg danger">${T('Hesabı Sil', 'Delete Account')}</b></button>` : ''}</div>
    <p class="footnote center">${cloudOn ? (u?.isGuest ? T('Misafir verileri bu cihazdaki anonim hesapta saklanır.', 'Guest data lives in an anonymous account on this device.') : T('Verilerin Firebase hesabında güvenle saklanır.', 'Your data is stored securely in your Firebase account.')) : T('Verilerin yalnızca bu tarayıcıda saklanır.', 'Your data is stored only in this browser.')}</p>`;

  return `<header class="page-head"><h1 class="large-title">${T('Ayarlar', 'Settings')}</h1></header>
    <div class="cols"><div class="col">${account}${learning}</div><div class="col">${appearance}${ai}${danger}</div></div>`;
}

// =====================================================================
// DERS
// =====================================================================
function openLesson(spec) {
  ui.lesson = { spec, phase: 'loading', error: null, content: null, index: 0, response: null, check: null, correct: 0, graded: 0, combo: 0,
    mistakes: [], writing: 0, speaking: 0, started: 0, reward: null, picked: [], answers: {}, listening: false, transcript: '' };
  render();
  loadLesson();
}

async function loadLesson() {
  const L = ui.lesson;
  L.phase = 'loading'; render();
  try {
    const k = lessonKey(L.spec);
    L.content = lcacheTake(k) || await fetchLesson(L.spec);
    try { learnWords(L.content); } catch { /* yoksay */ }
    clearBar('lesson');
    sfx('ready');
    if (L.content.vocabulary.length) { P().word = L.content.vocabulary[Math.floor(Math.random() * L.content.vocabulary.length)]; save(); }
    L.phase = 'intro';
  } catch (e) {
    clearBar('lesson');
    L.phase = 'failed'; L.error = e.message;
  }
  if (ui.lesson === L) render();
}

const lessonEx = () => ui.lesson.content.exercises[ui.lesson.index];
function responseEmpty(r) {
  if (!r) return true;
  if (r.type === 'skipped') return false;
  if (Array.isArray(r.value)) return r.value.length === 0 || r.value.some(v => !v);
  return !String(r.value || '').trim();
}
const TEACH = ['grammarTip', 'learn'];
const canCheck = () => { const ex = lessonEx(); return TEACH.includes(ex.type) || !responseEmpty(ui.lesson.response); };

function renderLesson() {
  const L = ui.lesson;
  const sk = D.SKILLS[L.spec.skill];
  if (L.phase === 'loading') {
    const tips = [T('Her gün az ama düzenli çalışmak, haftada bir uzun çalışmaktan daha etkilidir.', 'A little every day beats one long session a week.'),
      T('Yeni kelimeleri sesli tekrar etmek hafızaya yerleşmelerini hızlandırır.', 'Repeating new words out loud helps them stick.'),
      T('Hata yapmak öğrenmenin en hızlı yolu — hatalarını sonra tekrar edeceğiz.', "Mistakes are the fastest way to learn — we'll review yours."),
      T('Öğrendiğin bir cümleyi bugün gerçek hayatta kullanmayı dene.', 'Try using a sentence you learn today in real life.')];
    return `<div class="screen lesson center-col"><div class="nav-row">${closeBtn('closeLesson')}</div><div class="grow"></div>
      <div class="orb small" style="--c:${sk.color}">${I(SKILL_ICON[L.spec.skill], 30)}</div>
      <h2 class="title2 center">${esc(L.spec.title)}</h2><p class="secondary">${T('Dersin sana özel hazırlanıyor…', 'Preparing your personal lesson…')}</p>
      <div class="load-wrap">${loadBar('lesson', 14)}<span class="loadpct tertiary num">%4</span></div>
      <p class="secondary sm center tip-line">${I('bulb', 16)} ${tips[Math.floor(Math.random() * tips.length)]}</p>${WAIT_GAME}<div class="grow"></div></div>`;
  }
  if (L.phase === 'failed') {
    return `<div class="screen lesson center-col"><div class="grow"></div><span class="big-ic warn">${I('cloud', 40)}</span><h2 class="title2">${T('Ders hazırlanamadı', "Couldn't prepare the lesson")}</h2>
      <p class="secondary center">${esc(L.error)}</p><div class="grow"></div>
      <div class="dock static"><button class="btn-tint wide" data-act="retryLesson">${T('Tekrar Dene', 'Try Again')}</button><button class="link center-block" data-act="closeLesson">${T('Kapat', 'Close')}</button></div></div>`;
  }
  if (L.phase === 'intro') {
    const c = L.content;
    return `<div class="screen lesson"><div class="nav-row">${closeBtn('closeLesson')}</div>
      <div class="lesson-body"><span class="skill-pill" style="--c:${sk.color}">${I(SKILL_ICON[L.spec.skill], 15)} ${sk.title()}</span>
        <h1 class="large-title">${esc(L.spec.title)}</h1>${c.intro ? `<p class="secondary lead">${esc(c.intro)}</p>` : ''}
        ${c.vocabulary.length ? `<div class="section-label">${T('Bu Dersin Kelimeleri', 'Words in This Lesson')}</div><div class="list-card">${c.vocabulary.map(v => `
          <div class="row static vocab">${speakBtn(v.word)}<span class="grow"><b>${tlb(v.word)}</b><small>${esc(v.meaning)}</small>${v.example ? `<small class="example">${tlb(v.example)}</small>` : ''}</span></div>`).join('')}</div>` : ''}
        <p class="tertiary sm">${(() => { const n = c.exercises.filter(e => TEACH.includes(e.type)).length; return T(`${n} öğretici kart · ${c.exercises.length - n} alıştırma · yaklaşık ${L.spec.estimatedMinutes} dk`, `${n} teaching cards · ${c.exercises.length - n} exercises · about ${L.spec.estimatedMinutes} min`); })()}</p></div>
      ${glassDock(`<button class="btn-tint wide" data-act="beginLesson">${T('Başla', 'Start')}</button>`)}</div>`;
  }
  if (L.phase === 'done') return renderFinished(L.reward);

  const ex = lessonEx();
  const total = L.content.exercises.length;
  const frac = (L.index + (L.check && L.check !== 'checking' ? 1 : 0)) / total;
  const locked = !!L.check;
  let bottom;
  if (!L.check || L.check === 'checking') {
    bottom = glassDock(`<button class="btn-tint wide" id="checkBtn" data-act="check" ${canCheck() && !L.check ? '' : 'disabled'}>
      ${L.check === 'checking' ? `<span class="spinner"></span> ${T('Kontrol ediliyor…', 'Checking…')}` : ex.type === 'grammarTip' ? T('Anladım', 'Got It') : ex.type === 'learn' ? T('Öğrendim', 'Got It') : T('Kontrol Et', 'Check')}</button>`);
  } else {
    bottom = renderFeedback(L.check);
  }
  return `<div class="screen lesson"><div class="nav-row lesson-top">${closeBtn('quitLesson')}
      <div class="progress" role="progressbar" aria-valuemin="0" aria-valuemax="${total}" aria-valuenow="${L.index + 1}"><i style="width:${Math.max(4, frac * 100)}%"></i></div>${L.combo >= 2 ? `<span class="combo">${I('flame', 15)} ${L.combo}</span>` : `<span class="step-count">${L.index + 1}/${total}</span>`}</div>
    <div class="lesson-body" id="exBody">${renderExercise(ex, locked)}</div>${bottom}</div>`;
}

// Alttaki yüzen cam çubuk; içinde tek renkli ana düğme (liquid-glass.md › Color)
const glassDock = inner => `<div class="dock"><div class="glass dock-glass">${inner}</div></div>`;
const closeBtn = act => `<button class="round-btn bar-btn" data-act="${act}" aria-label="${T('Kapat', 'Close')}">${I('x', 18)}</button>`;

const KIND = {
  learn: ['sparkles', () => T('Yeni kelime', 'New word')],
  grammarTip: ['bulb', () => T('Gramer ipucu', 'Grammar tip')], multipleChoice: ['list', () => T('Çoktan seçmeli', 'Multiple choice')],
  translate: ['globe', () => T('Çeviri', 'Translate')], fillBlank: ['pencil', () => T('Boşluk doldurma', 'Fill the blank')],
  reorder: ['shuffle', () => T('Cümle kur', 'Build the sentence')], reading: ['book', () => T('Okuma', 'Reading')],
  listening: ['ear', () => T('Dinleme', 'Listening')], speaking: ['mic', () => T('Konuşma', 'Speaking')], writing: ['pencil', () => T('Yazma', 'Writing')],
};

function promptCard(text, speakable = true, fill = null) {
  const filled = fill !== null ? text.replace('___', fill || '___') : text;
  let html = fill !== null ? esc(text).replace('___', `<u class="blank">${fill ? esc(fill) : '&emsp;&emsp;'}</u>`) : esc(text);
  if (scriptMode() === 'latin' && D.hasCyrillic(filled)) html = fill !== null ? esc(D.translit(text)).replace('___', `<u class="blank">${fill ? esc(D.translit(fill)) : '&emsp;&emsp;'}</u>`) : esc(D.translit(text));
  else if (scriptMode() === 'both' && D.hasCyrillic(filled)) html += `<span class="translit">${esc(D.translit(filled.replace(/___/g, '…')))}</span>`;
  return `<div class="card prompt"><div class="grow prompt-text">${html}</div>${speakable ? speakBtn(text.replace(/___/g, '…')) : ''}</div>`;
}

function renderExercise(ex, locked) {
  const L = ui.lesson;
  const r = L.response;
  const dis = locked ? 'disabled' : '';
  const tile = `<span class="skill-tile" style="--c:${D.SKILLS[L.spec.skill].color};--s:28px" aria-hidden="true">${I(KIND[ex.type]?.[0] || 'list', 15)}</span>`;
  const head = TEACH.includes(ex.type) ? '' : `<div class="kind">${tile}<span><small>${KIND[ex.type][1]()}</small>${esc(ex.instruction || '')}</span></div>`;
  const choices = (options, fill) => {
    const sel = r?.type === 'choice' ? r.value : null;
    return (ex.prompt ? promptCard(ex.prompt, !fill || !sel, fill ? sel || '' : null) : '') + `<div class="list" role="radiogroup">` + options.map((o, i) => `
      <button class="option choice ${sel === o ? 'on' : ''}" data-act="choose" data-i="${i}" role="radio" aria-checked="${sel === o}" ${dis}><span class="grow"><b>${tlw(o)}</b></span><span class="radio">${sel === o ? I('check', 13) : ''}</span></button>`).join('') + `</div>`;
  };
  const latinHint = scriptOn() ? `<p class="footnote hint">${I('info', 13)} ${T(`${target().name()} Kiril veya Latin harfleriyle yazabilirsin`, `You can type ${target().name()} in Cyrillic or Latin letters`)}</p>` : '';
  const textArea = (ph, rows = 3) => `<textarea class="input answer" rows="${rows}" data-input="answer" placeholder="${ph}" ${dis} autocapitalize="sentences" autocomplete="off" spellcheck="false">${esc(r?.value || '')}</textarea>`;

  let body = '';
  switch (ex.type) {
    case 'learn':
      body = `<div class="kind teach">${I('sparkles', 15)} ${T('Yeni', 'New')}</div>
        <div class="card learn-card"><div class="learn-word"><span class="grow">${tlb(ex.word)}</span>${speakBtn(ex.word, false, 'md')}${speakBtn(ex.word, true, 'sm')}</div>
          <div class="learn-meaning">${esc(ex.meaning)}</div>
          ${ex.example ? `<div class="learn-example"><div class="row-gap"><span class="grow"><b>${tlb(ex.example)}</b></span>${speakBtn(ex.example, false, 'sm')}</div>${ex.exampleMeaning ? `<small>${esc(ex.exampleMeaning)}</small>` : ''}</div>` : ''}
          ${ex.note ? `<p class="learn-note">${I('bulb', 15)} <span>${tli(ex.note)}</span></p>` : ''}</div>`;
      break;
    case 'grammarTip':
      body = `<div class="kind teach">${I('bulb', 15)} ${T('Gramer ipucu', 'Grammar tip')}</div><h2 class="title2">${tli(ex.instruction || T('Gramer ipucu', 'Grammar tip'))}</h2>
        <div class="card tip">${tli(ex.prompt.replace(/\\n/g, '\n'))}</div>${ex.explanation ? `<p class="secondary">${tli(ex.explanation)}</p>` : ''}`;
      break;
    case 'multipleChoice': body = choices(ex.options || [], false); break;
    case 'fillBlank': body = ex.options?.length ? choices(ex.options, true) : promptCard(ex.prompt) + textArea(T('Boşluğu doldur', 'Fill in the blank'), 2) + latinHint; break;
    case 'translate': body = promptCard(ex.prompt, D.hasCyrillic(ex.prompt) || !scriptOn()) + textArea(T('Çevirini yaz', 'Type your translation')) + latinHint; break;
    case 'reorder': {
      const words = ex.words || [];
      body = `<div class="card prompt"><div class="prompt-text">${esc(ex.prompt)}</div></div>
        <div class="answer-line">${L.picked.map(i => `<button class="word" data-act="unpick" data-i="${i}" ${dis}>${tlw(words[i])}</button>`).join('')}</div>
        <div class="bank">${words.map((w, i) => L.picked.includes(i) ? `<span class="word ghost">${tlw(w)}</span>` : `<button class="word" data-act="pick" data-i="${i}" ${dis}>${tlw(w)}</button>`).join('')}</div>`;
      break;
    }
    case 'reading':
      body = `<div class="card passage"><div class="row-gap">${speakBtn(ex.passage)}${speakBtn(ex.passage, true)}</div><p>${tlb(ex.passage, 'block')}</p></div>` +
        (ex.questions || []).map((q, qi) => `<h3 class="headline q">${qi + 1}. ${tli(q.question)}</h3><div class="list">${(q.options || []).map((o, oi) => `
          <button class="option compact ${L.answers[qi] === o ? 'on' : ''}" data-act="readAns" data-q="${qi}" data-i="${oi}" ${dis}><span class="grow"><b>${tlw(o)}</b></span><span class="radio">${L.answers[qi] === o ? I('check', 13) : ''}</span></button>`).join('')}</div>`).join('');
      break;
    case 'listening':
      body = `<div class="listen">${speakBtn(ex.prompt, false, 'xl')}${speakBtn(ex.prompt, true, 'md')}</div>${textArea(T(`Duyduğunu ${target().name()} yaz`, `Type what you hear in ${target().name()}`), 2)}${latinHint}`;
      break;
    case 'speaking':
      body = promptCard(ex.prompt) + `<div class="mic-wrap"><button class="mic ${L.listening ? 'rec' : ''}" data-act="mic" ${dis} aria-label="${T('Mikrofon', 'Microphone')}">${I(L.listening ? 'stop' : 'mic', 34)}</button>
        <p class="secondary sm">${L.listening ? T('Dinliyorum… bitince dokun', 'Listening… tap when done') : SR ? T('Mikrofona dokun ve konuş', 'Tap the mic and speak') : T('Bu tarayıcıda konuşma tanıma yok — cevabını yaz', 'No speech recognition here — type your answer')}</p></div>
        ${SR ? (L.transcript ? `<div class="card"><small class="tertiary">${T('Algılanan', 'Heard')}</small><div id="transcript"><b>${esc(L.transcript)}</b></div></div>` : '<div id="transcript"></div>') : textArea(T('Cevabını yaz', 'Type your answer'), 2)}
        ${locked ? '' : `<button class="link center-block" data-act="skipSpeak">${T('Şu an konuşamıyorum', "Can't speak right now")}</button>`}`;
      break;
    case 'writing':
      body = `<div class="card prompt"><div class="prompt-text">${tli(ex.prompt)}</div></div>${textArea(T('Buraya yaz…', 'Write here…'), 7)}${latinHint}
        <div class="row-between tertiary xs"><span id="wc">${wordCount(r?.value)} ${T('kelime', 'words')}</span><span>${I('sparkles', 13)} ${T('Yapay zekâ değerlendirecek', 'AI will review it')}</span></div>`;
      break;
  }
  return head + body;
}
const wordCount = s => String(s || '').trim().split(/\s+/).filter(Boolean).length;

function renderFeedback(res) {
  const titles = res.correct ? [T('Harika', 'Awesome'), T('Mükemmel', 'Perfect'), T('Çok iyi', 'Great job'), T('Aynen böyle', 'Nailed it')] : [T('Neredeyse', 'Not quite')];
  const title = titles[Math.floor(Math.random() * titles.length)];
  return `<div class="dock"><div class="glass feedback ${res.correct ? 'good' : 'bad'}" role="status">
    <div class="row-between"><b class="fb-title"><span class="fb-ic">${I(res.correct ? 'check' : 'x', 18)}</span>${title}</b>${res.score != null ? `<span class="score big">${res.score}</span>` : ''}</div>
    <div class="fb-body">
      ${res.correctAnswer ? `<div><small>${T('Doğru cevap', 'Correct answer')}</small><div class="row-gap"><b class="grow">${tlb(res.correctAnswer)}</b>${speakBtn(res.correctAnswer, false, 'sm')}</div></div>` : ''}
      ${res.corrected ? `<div><small>${T('Düzeltilmiş hali', 'Corrected version')}</small><div>${tlb(res.corrected)}</div></div>` : ''}
      ${res.feedback ? `<div class="fb-text">${tli(res.feedback)}</div>` : ''}
    </div>
    <button class="btn-tint wide" data-act="nextEx">${T('Devam', 'Continue')}</button></div></div>`;
}

function renderFinished(rw) {
  const tile = (ic, title, val, c) => `<div class="card rtile" style="--c:${c}">${I(ic, 18)}<b>${val}</b><small>${title}</small></div>`;
  return `<div class="screen lesson center-col finished"><canvas id="confetti"></canvas><div class="grow"></div>
    <div class="finish-ring">${ring(rw.accuracy, 132, 14, 'var(--green)', 'var(--green)')}<span>${I(rw.goalJustMet ? 'flame' : 'check', 46)}</span></div>
    <h1 class="display">${T('Ders tamamlandı', 'Lesson complete')}</h1>
    <p class="secondary center lead">${esc(plain(D.afterLesson(rw.accuracy, S.profile.goal)))}</p>
    <div class="rtiles">${tile('bolt', 'XP', `+${rw.xp}`, '#8B7CFF')}${tile('target', T('Doğruluk', 'Accuracy'), T('%' + Math.round(rw.accuracy * 100), Math.round(rw.accuracy * 100) + '%'), '#2EBD85')}${tile('clock', T('Süre', 'Time'), minutesLabel(Math.max(1, Math.round(rw.seconds / 60))), '#3E8BFF')}</div>
    ${rw.goalJustMet ? `<div class="card banner flame-banner"><span class="banner-ic">${I('flame', 20)}</span><div class="grow"><b>${T('Günlük hedef tamamlandı', 'Daily goal complete')}</b><small>${T(`${rw.streak} günlük seri`, `${rw.streak}-day streak`)}</small></div></div>` : ''}
    ${rw.achievements.map(a => `<div class="card banner"><span class="medal">${a.icon}</span><div class="grow"><b>${T('Yeni rozet', 'New badge')}: ${a.t()}</b><small>${a.d()}</small></div><span class="tertiary sm">+20 ${I('gem', 13)}</span></div>`).join('')}
    <p class="gem-text">${I('gem', 16)} +${rw.gems}</p><div class="grow"></div>
    <div class="dock static"><button class="btn-tint wide" data-act="closeLesson">${T('Devam', 'Continue')}</button></div></div>`;
}

function confetti() {
  const c = document.getElementById('confetti');
  if (!c || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const ctx = c.getContext('2d');
  const W = (c.width = innerWidth), H = (c.height = innerHeight);
  const colors = ['#636AFF', '#FF5E8A', '#FFC24B', '#2EBD85', '#5AC8FA', '#B48CFF'];
  const ps = Array.from({ length: 90 }, () => ({ x: Math.random() * W, y: -20 - Math.random() * H * 0.5, vy: 1.6 + Math.random() * 2.6, vx: -0.8 + Math.random() * 1.6,
    s: 5 + Math.random() * 5, r: Math.random() * 6, vr: -0.15 + Math.random() * 0.3, c: colors[Math.floor(Math.random() * colors.length)] }));
  const start = performance.now();
  (function frame(t) {
    if (!document.body.contains(c)) return;
    ctx.clearRect(0, 0, W, H);
    for (const p of ps) {
      p.x += p.vx; p.y += p.vy; p.r += p.vr;
      ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(p.r); ctx.globalAlpha = 0.85; ctx.fillStyle = p.c;
      ctx.beginPath(); ctx.roundRect(-p.s / 2, -p.s / 4, p.s, p.s / 2, 2); ctx.fill(); ctx.restore();
    }
    if (t - start < 4500) requestAnimationFrame(frame); else ctx.clearRect(0, 0, W, H);
  })(start);
}

async function doCheck() {
  const L = ui.lesson;
  const ex = lessonEx();
  if (TEACH.includes(ex.type)) { sfx('learn'); return nextExercise(); }
  stopListening();
  L.check = 'checking'; render();
  const res = await evaluateExercise(ex, L.response);
  if (ui.lesson !== L) return;
  if (!res.uncounted) {
    L.graded++;
    if (res.correct) { L.correct++; L.combo++; } else { L.combo = 0; L.mistakes.push(`${ex.type}: ${String(ex.prompt).slice(0, 80)} → ${String(ex.answer || '').slice(0, 80)}`); }
  }
  if (ex.type === 'writing') L.writing++;
  if (ex.type === 'speaking' && L.response?.type !== 'skipped') L.speaking++;
  if (navigator.vibrate) navigator.vibrate(res.correct ? 15 : [25, 40, 25]);
  sfx(res.uncounted ? 'tap' : !res.correct ? 'wrong' : L.combo >= 3 && L.combo % 3 === 0 ? 'combo' : 'correct');
  L.check = res;
  render();
}

function nextExercise() {
  const L = ui.lesson;
  L.response = null; L.check = null; L.picked = []; L.answers = {}; L.transcript = ''; L.listening = false;
  if (L.index + 1 < L.content.exercises.length) {
    L.index++;
    render();
    const ex = lessonEx();
    if (ex.type === 'listening') setTimeout(() => speak(ex.prompt), 400);
    document.getElementById('exBody')?.scrollTo(0, 0);
  } else {
    const max = Math.max(L.spec.estimatedMinutes, 5) * 120;
    const seconds = Math.min(Math.max(Math.round((Date.now() - L.started) / 1000), 30), max);
    L.reward = recordLesson(L.spec, L.correct, L.graded, seconds, L.mistakes, L.writing, L.speaking);
    L.phase = 'done';
    sfx('complete');
    prefetchNext(2500);
    render();
  }
}

// =====================================================================
// SOHBET
// =====================================================================
function openChat(id) {
  const scenario = id === 'free' ? D.freeScenario() : D.scenarios(S.profile.goal).find(s => s.id === id);
  ui.chat = { scenario, messages: [], thinking: false, error: null, started: Date.now(), userCount: 0, input: '', listening: false };
  render();
  requestReply();
}

function closeChat() {
  const c = ui.chat;
  stopListening();
  if ('speechSynthesis' in window) speechSynthesis.cancel();
  ui.chat = null;
  recordTutor(c, Math.round((Date.now() - c.started) / 1000));
  render();
  applyRemote(queuedRemote);
}

async function requestReply() {
  const c = ui.chat;
  c.thinking = true; c.error = null; render();
  const history = [{ role: 'user', content: '(Start the role-play now with your first line. Greet me and set the scene.)' },
    ...c.messages.map(m => ({ role: m.user ? 'user' : 'assistant', content: m.text }))];
  try {
    const turn = await AI.tutorReply(c.scenario, history, S.profile);
    if (turn.correction) { const lu = [...c.messages].reverse().find(m => m.user); if (lu) lu.correction = turn.correction; }
    c.messages.push({ user: false, text: turn.reply, translation: turn.translation, show: true });
    sfx('receive');
    if (localStorage.getItem('lp-autospeak') !== '0') speak(turn.reply);
  } catch (e) {
    c.error = e.message;
  }
  c.thinking = false;
  if (ui.chat === c) render();
}

function sendChat() {
  const c = ui.chat;
  const text = c.input.trim();
  if (!text || c.thinking) return;
  stopListening();
  c.messages.push({ user: true, text });
  sfx('send');
  c.input = '';
  c.userCount++;
  requestReply();
}

function renderChat() {
  const c = ui.chat;
  const auto = localStorage.getItem('lp-autospeak') !== '0';
  return `<div class="screen chat"><div class="chat-head"><button class="round-btn bar-btn" data-act="closeChat" aria-label="${T('Geri', 'Back')}">${I('back', 20)}</button>
      <div class="glass title-capsule"><b>${T('Eğitmen', 'Tutor')}</b><small>${esc(c.scenario.title)}</small></div>
      <button class="round-btn bar-btn" data-act="toggleAutoSpeak" aria-pressed="${auto}" aria-label="${T('Otomatik seslendirme', 'Auto speak')}">${I(auto ? 'speaker' : 'speakerOff', 18)}</button></div>
    <div class="chat-body" id="chatBody">
      <p class="chat-stamp">${new Intl.DateTimeFormat(locale(), { weekday: 'long', hour: '2-digit', minute: '2-digit' }).format(c.started)} · ${target().flag} ${target().name()}</p>
      ${c.messages.map((m, i) => `<div class="msg ${m.user ? 'me' : 'ai'}">
        <div class="bubble-row"><div class="bubble" ${m.user ? '' : `data-act="toggleTr" data-i="${i}"`}>${m.user ? esc(m.text) : tlb(m.text)}</div>
          ${m.user ? '' : `<button class="icon-plain" data-act="speak" data-text="${esc(m.text)}" aria-label="${T('Dinle', 'Listen')}">${I('speaker', 17)}</button>`}</div>
        ${!m.user && m.show && m.translation ? `<small class="tr">${esc(m.translation)}</small>` : ''}
        ${m.correction ? `<div class="correction"><i></i><span><b>${T('İpucu', 'Tip')}:</b> ${tli(m.correction)}</span></div>` : ''}</div>`).join('')}
      ${c.thinking ? '<div class="msg ai"><div class="bubble typing" aria-label="…"><i></i><i></i><i></i></div></div>' : ''}
      ${c.thinking && !c.messages.length ? WAIT_GAME : ''}
      ${c.error ? `<div class="center-col"><p class="form-error">${esc(c.error)}</p><button class="link" data-act="retryChat">${T('Tekrar Dene', 'Retry')}</button></div>` : ''}
    </div>
    <div class="composer">
      <button class="round-btn ${c.listening ? 'rec' : 'bar-btn'}" data-act="chatMic" aria-label="${T('Mikrofon', 'Microphone')}">${I(c.listening ? 'stop' : 'mic', 19)}</button>
      <div class="glass composer-field"><textarea rows="1" id="chatInput" data-input="chat" aria-label="${T('Mesaj', 'Message')}" placeholder="${T(`${target().name()} yanıt ver…`, `Reply in ${target().name()}…`)}">${esc(c.input)}</textarea>
      <button class="send" data-act="sendChat" id="sendBtn" ${c.input.trim() && !c.thinking ? '' : 'disabled'} aria-label="${T('Gönder', 'Send')}">${I('send', 17)}</button></div></div></div>`;
}

// Sürüklenebilir cam kapsül: parmağı 1:1 izler, bırakınca hızını koruyarak yayla yerine oturur
function initGlassPreview() {
  const box = document.getElementById('glassPreview'), blob = document.getElementById('glassBlob');
  if (!box || !blob) return;
  const W = () => box.clientWidth - blob.offsetWidth, H = () => box.clientHeight - blob.offsetHeight;
  let x = W() * 0.62, y = H() * 0.72, vx = 0, vy = 0, tx = x, ty = y, drag = null, raf = 0, hist = [];
  const put = () => { blob.style.transform = `translate(${x}px, ${y}px)`; };
  put();
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const step = () => { // kritik sönümlü yay (sıçramasız): response ≈ 0.4 sn
    const k = 247, c = 31.4, dt = 1 / 60;
    vx += (k * (tx - x) - c * vx) * dt; vy += (k * (ty - y) - c * vy) * dt;
    x += vx * dt; y += vy * dt; put();
    if (Math.abs(tx - x) + Math.abs(ty - y) + Math.abs(vx) + Math.abs(vy) > 0.5) raf = requestAnimationFrame(step); else { x = tx; y = ty; put(); }
  };
  const clamp = (v, max) => Math.max(0, Math.min(max, v));
  blob.addEventListener('pointerdown', e => {
    cancelAnimationFrame(raf); blob.setPointerCapture(e.pointerId);
    drag = { ox: e.clientX - x, oy: e.clientY - y }; hist = [{ t: e.timeStamp, x: e.clientX, y: e.clientY }];
  });
  blob.addEventListener('pointermove', e => {
    if (!drag) return;
    const rb = (o, d) => o < 0 ? o * 0.35 : o > d ? d + (o - d) * 0.35 : o; // kenarda yumuşak direnç
    x = rb(e.clientX - drag.ox, W()); y = rb(e.clientY - drag.oy, H()); put();
    hist.push({ t: e.timeStamp, x: e.clientX, y: e.clientY }); if (hist.length > 5) hist.shift();
  });
  const end = () => {
    if (!drag) return; drag = null;
    const a = hist[0], b = hist[hist.length - 1], dt = Math.max(1, b.t - a.t) / 1000;
    vx = (b.x - a.x) / dt; vy = (b.y - a.y) / dt;
    const proj = v => (v / 1000) * 0.99 / (1 - 0.99); // Apple'ın momentum izdüşümü
    tx = clamp(x + proj(vx), W()); ty = clamp(y + proj(vy), H());
    if (reduce) { x = tx; y = ty; put(); return; }
    raf = requestAnimationFrame(step);
  };
  blob.addEventListener('pointerup', end); blob.addEventListener('pointercancel', end);
}

// =====================================================================
// RENDER
// =====================================================================
const TABS = ['home', 'practice', 'stats', 'settings'];
let pillFrom = 0;
function renderTabbar() {
  const tab = (r, ic, label) => `<button class="${ui.route === r ? 'on' : ''}" data-act="tab" data-v="${r}" ${ui.route === r ? 'aria-current="page"' : ''}>${I(ui.route === r ? ic + 'Fill' : ic, 22)}<small>${label}</small></button>`;
  const to = Math.max(0, TABS.indexOf(ui.route));
  // Geniş ekranda (masaüstü web) sekmeler üstte ortalanmış cam kapsüle dönüşür; logo solda, dil çipi sağda.
  return `<div class="desk-brand" aria-hidden="true">${glyph(36)}<b>LinguaPath</b></div>
    <nav class="tabbar" aria-label="${T('Sekmeler', 'Tabs')}"><i class="pill" style="--i:${pillFrom}" data-to="${to}"></i>${tab('home', 'house', T('Bugün', 'Today'))}${tab('practice', 'chat', T('Pratik', 'Practice'))}${tab('stats', 'chart', T('İlerleme', 'Progress'))}${tab('settings', 'gear', T('Ayarlar', 'Settings'))}</nav>`;
}

const splash = () => `<div class="screen splash">${glyph(88)}<span class="spinner large"></span></div>`;

function needsAuth() {
  if (cloudOn) return optimistic && !Cloud.state.ready ? false : !Cloud.state.user;
  return !S.profile && !localStorage.getItem(LOCAL_START);
}

let lastView = '';
function render() {
  ringSeq = 0;
  setLang(S.profile?.appLanguage || ui.draft?.appLanguage || getLang());
  Cloud.setLanguage(getLang());
  let html, view;
  if ((!Cloud.state.ready && !optimistic) || ui.loadingUser) { html = splash(); view = 'splash'; }
  else if (needsAuth()) { html = `<div class="screen">${renderAuth(false)}</div>`; view = 'auth'; }
  else if (ui.authSheet) { html = `<div class="screen">${renderAuth(true)}</div>`; view = 'sheet'; }
  else if (!S.profile) { html = renderOnboarding(); view = 'ob' + ui.step; }
  else if (ui.lesson) { html = renderLesson(); view = 'lesson'; }
  else if (ui.chat) { html = renderChat(); view = 'chat'; }
  else {
    const page = { home: renderHome, practice: renderPractice, stats: renderStats, settings: renderSettings }[ui.route] || renderHome;
    html = `<div class="edge-top" aria-hidden="true"></div><main class="page">${page()}</main><div class="edge-bottom" aria-hidden="true"></div>${renderTabbar()}`;
    view = 'tab-' + ui.route + (ui.editing || '');
  }
  $app.innerHTML = html;
  if (view !== lastView) { $app.querySelector('main, .screen')?.classList.add('enter'); lastView = view; }
  const pill = $app.querySelector('.tabbar .pill');
  if (pill) { const to = +pill.dataset.to; if (to !== pillFrom) requestAnimationFrame(() => requestAnimationFrame(() => pill.style.setProperty('--i', to))); pillFrom = to; }
  initGlassPreview();
  mountGames();
  if (document.getElementById('confetti')) confetti();
  const cb = document.getElementById('chatBody');
  if (cb) cb.scrollTop = cb.scrollHeight;
  const ans = $app.querySelector('textarea.answer:not([disabled])');
  if (ans && !('ontouchstart' in window)) ans.focus();
}

// =====================================================================
// OLAYLAR
// =====================================================================
function resetUI() {
  Object.assign(ui, { route: 'home', unit: null, langMenu: false, addLang: null, step: 0, draft: null, aiForm: null, lesson: null, chat: null, editing: null, editProfile: null, authSheet: false, authForm: null });
}

const actions = {
  // --- giriş
  authLang: el => { setLang(el.dataset.v); if (ui.draft) ui.draft.appLanguage = el.dataset.v; localStorage.setItem('lp-ui-lang', el.dataset.v); render(); },
  authMode: el => { const f = ui.authForm || newAuthForm(); ui.authForm = { ...f, mode: el.dataset.v, error: null, info: null }; render(); },
  authGoogle: () => runAuth('google', Cloud.signInWithGoogle),
  authApple: () => runAuth('apple', Cloud.signInWithApple),
  authGuest: () => {
    if (!cloudOn) { localStorage.setItem(LOCAL_START, '1'); ui.authForm = null; render(); return; }
    runAuth('guest', Cloud.continueAsGuest);
  },
  authSubmit: () => {
    const f = ui.authForm;
    if (!f.email.trim()) { f.error = T('E-posta adresini yaz.', 'Enter your email address.'); render(); return; }
    if (f.mode !== 'reset' && !f.password) { f.error = T('Şifreni yaz.', 'Enter your password.'); render(); return; }
    if (f.mode === 'reset') {
      return runAuth('email', async () => { await Cloud.resetPassword(f.email); f.info = T('Sıfırlama bağlantısı gönderildi. Gelen kutunu kontrol et.', 'Reset link sent. Check your inbox.'); });
    }
    if (f.mode === 'signup') return runAuth('email', () => Cloud.signUpWithEmail(f.email, f.password, f.name || S.profile?.name || ''));
    return runAuth('email', () => Cloud.signInWithEmail(f.email, f.password));
  },
  openAuthSheet: () => { ui.authSheet = true; ui.authForm = newAuthForm('choose'); render(); window.scrollTo(0, 0); },
  closeAuthSheet: () => { ui.authSheet = false; ui.authForm = null; render(); },
  hideGuest: () => { sessionStorage.setItem('lp-hide-guest', '1'); render(); },
  signOut: async () => {
    const guest = Cloud.state.user?.isGuest;
    const msg = guest
      ? T('Misafir hesabından çıkarsan ilerlemen kalıcı olarak kaybolur. Önce hesap oluşturmanı öneririz. Yine de çıkılsın mı?', 'If you sign out of a guest account your progress is lost for good. We recommend creating an account first. Sign out anyway?')
      : T('Çıkış yapılsın mı? İlerlemen hesabında güvende kalır.', 'Sign out? Your progress stays safe in your account.');
    if (!confirm(msg)) return;
    await Cloud.signOut();
    optimistic = false;
    localStorage.removeItem(STORE); AI.keys.clearAll();
    S = blank(); resetUI(); render();
  },
  deleteAccount: async () => {
    if (!confirm(T('Hesabın ve buluttaki tüm verilerin kalıcı olarak silinecek. Emin misin?', 'Your account and all cloud data will be permanently deleted. Are you sure?'))) return;
    try {
      await Cloud.deleteAccount();
      localStorage.removeItem(STORE); AI.keys.clearAll();
      S = blank(); resetUI(); render();
      toast(T('Hesabın silindi', 'Your account was deleted'));
    } catch (e) { toast(e.message); }
  },
  toggleSyncKeys: () => {
    const on = !syncKeysOn();
    localStorage.setItem('lp-sync-keys', on ? '1' : '0');
    if (on) { const keys = {}; for (const p of Object.keys(AI.PROVIDERS)) keys[p] = AI.keys.get(p); Cloud.saveSettings({ keys }); }
    else Cloud.saveSettings({ keys: Object.fromEntries(Object.keys(AI.PROVIDERS).map(p => [p, ''])) });
    render();
  },
  // --- onboarding
  obLang: el => { ui.draft.appLanguage = el.dataset.v; setLang(el.dataset.v); ui.draft.targets = ui.draft.targets.filter(c => D.APP_LANGS[el.dataset.v].targets.includes(c)); render(); },
  obTarget: el => { const t = ui.draft.targets; const i = t.indexOf(el.dataset.v); i >= 0 ? t.splice(i, 1) : t.push(el.dataset.v); render(); },
  obLevel: el => { ui.draft.levels[el.dataset.c] = el.dataset.v; render(); },
  obSet: el => { ui.draft[el.dataset.k] = el.dataset.v; render(); },
  obSkill: el => { const s = ui.draft.skills; const i = s.indexOf(el.dataset.v); i >= 0 ? s.splice(i, 1) : s.push(el.dataset.v); render(); },
  obAllSkills: () => { ui.draft.skills = [...D.SKILL_ORDER]; render(); },
  obDaily: el => { ui.draft.dailyMinutes = Number(el.dataset.v); render(); },
  obBack: () => { ui.step = Math.max(0, ui.step - 1); render(); },
  obNext: () => {
    const step = STEPS[ui.step];
    if (step === 'preview') {
      S.profile = profileFromDraft(ui.draft);
      S.plan = ui.draft.plan; S.plans = {};
      save();
      ui.draft = null; ui.step = 0; ui.route = 'home';
      sfx('start');
      render();
      loadMotivation();
      prefetchNext(300);
      return;
    }
    if (step === 'ai') setKey(ui.aiForm.provider, ui.aiForm.key);
    ui.step++;
    render();
    window.scrollTo(0, 0);
    if (STEPS[ui.step] === 'generating') runGeneration();
  },
  // --- yapay zekâ formu
  aiProvider: el => { ui.aiForm = newAIForm(el.dataset.v); render(); },
  aiReveal: () => { ui.aiForm.reveal = !ui.aiForm.reveal; render(); },
  aiTest: async () => {
    const f = ui.aiForm; f.testing = true; f.testMsg = null; render();
    try { await AI.testConnection(f); f.testOk = true; f.testMsg = T('Bağlantı başarılı', 'Connected successfully'); }
    catch (e) { f.testOk = false; f.testMsg = e.message; }
    f.testing = false; render();
  },
  aiSave: () => {
    const f = ui.aiForm;
    setKey(f.provider, f.key);
    S.profile.aiProvider = f.provider; S.profile.aiModel = f.model.trim() || AI.PROVIDERS[f.provider].model;
    save(); ui.editing = null; toast(T('Yapay zekâ ayarları kaydedildi', 'AI settings saved'), 'check'); render();
  },
  // --- gezinme
  tab: el => { if (ui.route !== el.dataset.v) sfx('tap'); ui.route = el.dataset.v; ui.editing = null; ui.langMenu = false; render(); window.scrollTo(0, 0); },
  startLesson: el => { const l = allLessons().find(x => x.id === el.dataset.id); if (l) openLesson(l); },
  lockedNode: () => { toast(T('Önce önceki dersleri tamamla', 'Finish the previous lessons first'), 'lock'); navigator.vibrate?.(30); },
  extendPlan: async () => {
    ui.busy.extend = true; render();
    try { const units = await AI.generateNextUnits(S.plan, S.profile, P().recentMistakes); S.plan.units.push(...units); save(); sfx('ready'); prefetchNext(); }
    catch (e) { toast(e.message); }
    ui.busy.extend = false; render();
  },
  // --- ders
  retryLesson: () => loadLesson(),
  closeLesson: () => { stopListening(); ui.lesson = null; render(); applyRemote(queuedRemote); },
  quitLesson: () => { if (confirm(T('Dersten çıkmak istiyor musun? İlerlemen kaydedilmeyecek.', "Quit the lesson? Your progress won't be saved."))) { stopListening(); window.speechSynthesis?.cancel(); ui.lesson = null; render(); applyRemote(queuedRemote); } },
  beginLesson: () => { sfx('start'); ui.lesson.started = Date.now(); ui.lesson.phase = 'ex'; render(); const ex = lessonEx(); if (ex.type === 'listening') setTimeout(() => speak(ex.prompt), 400); },
  check: () => { if (canCheck()) doCheck(); },
  nextEx: () => nextExercise(),
  choose: el => { sfx('select'); const ex = lessonEx(); ui.lesson.response = { type: 'choice', value: ex.options[Number(el.dataset.i)] }; render(); },
  pick: el => { sfx('tap'); ui.lesson.picked.push(Number(el.dataset.i)); updateReorder(); },
  unpick: el => { sfx('tap'); ui.lesson.picked = ui.lesson.picked.filter(i => i !== Number(el.dataset.i)); updateReorder(); },
  readAns: el => {
    const ex = lessonEx(); const q = Number(el.dataset.q);
    ui.lesson.answers[q] = ex.questions[q].options[Number(el.dataset.i)];
    ui.lesson.response = { type: 'answers', value: ex.questions.map((_, i) => ui.lesson.answers[i] || '') };
    render();
  },
  mic: () => {
    const L = ui.lesson;
    if (L.listening) { stopListening(); return; }
    if (startListening(t => { L.transcript = t; L.response = { type: 'text', value: t }; const el = document.getElementById('transcript'); if (el) el.innerHTML = `<b>${esc(t)}</b>`; },
      () => {
        L.listening = false;
        if (ui.lesson !== L) return;
        // Konuşma bitti: söylenen varsa otomatik kontrol et
        if (L.transcript.trim() && !L.check && lessonEx().type === 'speaking') doCheck(); else render();
      })) { L.listening = true; render(); }
  },
  skipSpeak: () => { stopListening(); ui.lesson.response = { type: 'skipped' }; doCheck(); },
  speak: el => speak(el.dataset.text, !!el.dataset.slow),
  // --- pratik
  openChat: el => openChat(el.dataset.id),
  quick: el => openLesson(quickSpec(el.dataset.v)),
  review: () => openLesson(reviewSpec()),
  closeChat: () => closeChat(),
  retryChat: () => requestReply(),
  sendChat: () => sendChat(),
  toggleTr: el => { const m = ui.chat.messages[Number(el.dataset.i)]; m.show = !m.show; render(); },
  toggleAutoSpeak: () => { localStorage.setItem('lp-autospeak', localStorage.getItem('lp-autospeak') === '0' ? '1' : '0'); render(); },
  chatMic: () => {
    const c = ui.chat;
    if (c.listening) { stopListening(); return; }
    if (startListening(t => { c.input = t; const i = document.getElementById('chatInput'); if (i) i.value = t; const b = document.getElementById('sendBtn'); if (b) b.disabled = !t.trim(); },
      () => { c.listening = false; if (ui.chat === c) render(); })) { c.listening = true; render(); }
  },
  // --- ilerleme
  buyFreeze: () => {
    if (P().gems >= 100 && P().streakFreezes < 3) { P().gems -= 100; P().streakFreezes++; save(); toast(T('Seri dondurucu alındı', 'Streak freeze purchased'), 'snow'); render(); }
    else toast(T('Yeterli elmas yok ya da limit dolu.', 'Not enough gems or limit reached.'));
  },
  // --- ayarlar
  settingsBack: () => { ui.editing = null; render(); },
  editAI: () => { ui.aiForm = newAIForm(S.profile.aiProvider, S.profile.aiModel); ui.editing = 'ai'; render(); },
  editLearning: () => { ui.editProfile = JSON.parse(JSON.stringify(S.profile)); ui.editing = 'learning'; render(); },
  epSkill: el => { const s = ui.editProfile.skills; const i = s.indexOf(el.dataset.v); if (i >= 0) { if (s.length > 1) s.splice(i, 1); } else s.push(el.dataset.v); ui.editProfile.skills = D.SKILL_ORDER.filter(k => s.includes(k)); render(); },
  epDaily: el => { ui.editProfile.dailyMinutes = Number(el.dataset.v); render(); },
  epSave: () => {
    const old = S.profile, e = ui.editProfile;
    const needsPlan = ['goal', 'level', 'goalDetails'].some(k => old[k] !== e[k]) || old.skills.join() !== e.skills.join();
    e.languages = e.languages.map(l => (l.code === e.target ? { ...l, level: e.level } : l));
    if (old.goal !== e.goal || old.skills.join() !== e.skills.join()) S.plans = {}; // diğer dillerin planları yeni amaçla yeniden hazırlanır
    S.profile = e; save(); ui.editing = null; render();
    if (needsPlan) regenPlan(false);
  },
  editLangs: () => { ui.editing = 'langs'; ui.addLang = null; ui.langMenu = false; ui.route = 'settings'; render(); window.scrollTo(0, 0); },
  langMenu: () => { ui.langMenu = !ui.langMenu; render(); },
  switchLang: el => { ui.langMenu = false; switchLang(el.dataset.v); },
  removeLang: el => {
    const p = S.profile, c = el.dataset.v;
    if (c === p.target || !confirm(T(`${D.TARGETS[c].name()} listenden kaldırılsın mı? O dilin planı silinir.`, `Remove ${D.TARGETS[c].name()}? Its plan will be deleted.`))) return;
    p.languages = p.languages.filter(l => l.code !== c); delete S.plans[c]; save(); render();
  },
  pickAddLang: el => { ui.addLang = { code: el.dataset.v, level: ui.addLang?.level || 'beginner' }; render(); },
  addLangLevel: el => { ui.addLang.level = el.dataset.v; render(); },
  addLang: () => {
    const a = ui.addLang; if (!a?.code) return;
    S.profile.languages.push({ code: a.code, level: a.level }); ui.addLang = null;
    switchLang(a.code);
  },
  toggleSfx: () => { setSfx(!sfxOn()); sfx('select'); render(); },
  toggleFast: () => { AI.setFastMode(!AI.fastMode()); sfx('select'); render(); },
  setTranslit: el => { S.profile.translit = el.dataset.v; save(); render(); },
  regenPlan: () => regenPlan(false),
  stepDaily: el => { S.profile.dailyMinutes = Math.min(60, Math.max(5, S.profile.dailyMinutes + Number(el.dataset.v))); evaluateGoal(); save(); render(); },
  pickUnit: el => { ui.unit = Number(el.dataset.v); render(); },
  setTheme: el => { localStorage.setItem('lp-theme', el.dataset.v); applyPrefs(); render(); },
  setGlass: el => { localStorage.setItem('lp-glass', el.dataset.v); applyPrefs(); render(); },
  toggleRefract: () => { localStorage.setItem('lp-refract', prefs.refract ? '0' : '1'); applyPrefs(); render(); },
  setAppLang: el => {
    const p = S.profile, ui2 = el.dataset.v; p.appLanguage = ui2;
    // Arayüz dili artık öğrenilen dillerden biri olamaz
    p.languages = p.languages.filter(l => l.code !== ui2); delete S.plans[ui2];
    if (!p.languages.length) p.languages = [{ code: D.APP_LANGS[ui2].targets[0], level: p.level }];
    P().motivationDay = null;
    if (p.target === ui2) { switchLang(p.languages[0].code, true); loadMotivation(); return; }
    save(); render(); loadMotivation();
  },
  exportData: () => {
    const { profile, plan, progress } = S;
    const blob = new Blob([JSON.stringify({ profile, plan, progress }, null, 2)], { type: 'application/json' });
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = `linguapath-${dayKey()}.json`; a.click();
  },
  resetAll: () => {
    if (!confirm(T('İlerlemen ve planın silinecek, baştan başlayacaksın. Emin misin?', "Your progress and plan will be deleted and you'll start over. Are you sure?"))) return;
    const owner = S.owner, ownerGuest = S.ownerGuest;
    S = blank(); S.owner = owner; S.ownerGuest = ownerGuest;
    save(); resetUI(); render();
  },
};

function updateReorder() {
  const L = ui.lesson, ex = lessonEx();
  L.response = L.picked.length ? { type: 'text', value: L.picked.map(i => ex.words[i]).join(' ') } : null;
  render();
}

/** Aktif dili değiştirir: mevcut planı saklar, hedef dilin planını getirir (yoksa hazırlar). */
function switchLang(code, force = false) {
  const p = S.profile;
  if (!force && code === p.target) { render(); return; }
  if (S.plan && p.target !== code && p.languages.some(l => l.code === p.target)) S.plans[p.target] = S.plan;
  const entry = p.languages.find(l => l.code === code) || { code, level: 'beginner' };
  p.target = code; p.level = entry.level;
  S.plan = S.plans[code] || null; delete S.plans[code];
  ui.unit = null; ui.editing = null; ui.route = 'home'; P().motivationDay = null;
  save();
  toast(T(`${D.TARGETS[code].name()} aktif`, `${D.TARGETS[code].name()} is active`), 'globe');
  if (!S.plan) regenPlan(true); else render();
}

async function regenPlan(replaceOnFailure) {
  ui.busy.regen = true; render();
  try { S.plan = await AI.generatePlan(S.profile); sfx('ready'); toast(T('Yeni kişisel planın hazır', 'Your new personal plan is ready'), 'sparkles'); }
  catch (e) { if (replaceOnFailure || !S.plan) S.plan = D.fallbackPlan(S.profile); toast(e.message); }
  clearBar('regen');
  save(); ui.busy.regen = false; render();
  prefetchNext();
}

async function loadMotivation() {
  const p = S.profile;
  if (!p || P().motivationDay === dayKey()) return;
  let text = null;
  if (AI.keys.get(p.aiProvider)) { try { text = await AI.motivation(p, currentStreak(), P().totalXP, P().lastGoalDay === dayOffset(-1)); } catch { /* yerel mesaj */ } }
  if (S.profile !== p) return;
  P().motivationText = text || D.dailyMotivation(p);
  P().motivationDay = dayKey();
  save();
  if (!ui.lesson && !ui.chat && ui.route === 'home') render();
}

document.addEventListener('click', e => {
  if (ui.langMenu && !e.target.closest('.lang-chip-wrap')) { ui.langMenu = false; render(); return; }
  const el = e.target.closest('[data-act]');
  if (!el || el.disabled) return;
  const fn = actions[el.dataset.act];
  if (fn) { e.preventDefault(); fn(el, e); }
});

document.addEventListener('submit', e => { if (e.target.dataset?.form === 'auth') { e.preventDefault(); actions.authSubmit(); } });

document.addEventListener('input', e => {
  const el = e.target;
  const k = el.dataset?.input;
  if (!k) return;
  if (k === 'draftName') ui.draft.name = el.value;
  else if (k === 'draftDetails') ui.draft.goalDetails = el.value;
  else if (k === 'aiModel') ui.aiForm.model = el.value;
  else if (k === 'aiKey') {
    ui.aiForm.key = el.value.trim();
    const test = $app.querySelector('[data-act="aiTest"]'); if (test) test.disabled = !ui.aiForm.key;
    const next = $app.querySelector('[data-act="obNext"]');
    if (next && STEPS[ui.step] === 'ai') next.textContent = ui.aiForm.key ? T('Planımı Oluştur', 'Create My Plan') : T('Şimdilik Atla', 'Skip for Now');
  } else if (k === 'answer') {
    ui.lesson.response = { type: 'text', value: el.value };
    const b = document.getElementById('checkBtn'); if (b) b.disabled = !canCheck();
    const wc = document.getElementById('wc'); if (wc) wc.textContent = `${wordCount(el.value)} ${T('kelime', 'words')}`;
  } else if (k === 'chat') {
    ui.chat.input = el.value;
    el.style.height = 'auto'; el.style.height = Math.min(el.scrollHeight, 120) + 'px';
    const b = document.getElementById('sendBtn'); if (b) b.disabled = !el.value.trim() || ui.chat.thinking;
  } else if (k.startsWith('auth:')) {
    ui.authForm[k.slice(5)] = el.value;
  } else if (k.startsWith('ep:')) {
    ui.editProfile[k.slice(3)] = el.value;
  }
});

document.addEventListener('change', e => {
  const el = e.target;
  if (el.dataset?.input === 'importData' && el.files?.[0]) {
    el.files[0].text().then(t => {
      try {
        const j = JSON.parse(t); if (!j.profile) throw 0;
        const owner = S.owner, ownerGuest = S.ownerGuest;
        S = hydrate(j); S.owner = owner; S.ownerGuest = ownerGuest;
        save(); toast(T('İlerleme içe aktarıldı', 'Progress imported'), 'check'); render();
      } catch { toast(T('Geçersiz dosya', 'Invalid file')); }
    });
  }
});

document.addEventListener('keydown', e => {
  if (e.key !== 'Enter' || e.shiftKey || e.isComposing) return;
  if (e.target.id === 'chatInput') { e.preventDefault(); sendChat(); return; }
  if (e.target.dataset?.input?.startsWith('auth:')) { e.preventDefault(); actions.authSubmit(); return; }
  if (ui.lesson?.phase === 'ex') {
    if (e.target.tagName === 'TEXTAREA' && lessonEx().type === 'writing') return;
    e.preventDefault();
    if (ui.lesson.check && ui.lesson.check !== 'checking') nextExercise();
    else if (!ui.lesson.check && canCheck()) doCheck();
  }
});

document.addEventListener('visibilitychange', () => {
  if (document.hidden) { Cloud.flush(); return; }
  if (S.profile) { refreshStreak(); if (!ui.lesson && !ui.chat && !ui.authSheet) render(); }
});
window.addEventListener('pagehide', () => Cloud.flush());

// =====================================================================
// Başlat
// =====================================================================
if (localStorage.getItem('lp-ui-lang') && !S.profile) setLang(localStorage.getItem('lp-ui-lang'));
render();
if (cloudOn) {
  // Firebase 12 sn içinde hazır olmazsa (yavaş ağ, takılan depolama) beklemeyi bırak
  setTimeout(() => {
    if (Cloud.state.ready || !cloudOn) return;
    if (S.profile) { Cloud.state.ready = true; render(); return; } // önbellekle devam; oturum gelince eşitlenir
    Cloud.state.ready = true; cloudOn = false; render();
    toast(T('Hesap sunucusuna ulaşılamadı. Şimdilik bu cihazda devam ediliyor.', "Couldn't reach the account server. Continuing on this device for now."), 'cloud');
  }, 12000);
  Cloud.init({
    user: u => onUser(u),
    remote: d => onRemote(d),
    status: s => {
      if (s.error && !Cloud.state.user && ui.authForm) { ui.authForm.error = s.error; render(); return; }
      if (ui.route === 'settings' && !ui.lesson && !ui.chat && !ui.editing && !document.activeElement?.matches('input,textarea')) render();
    },
  }).catch(e => {
    console.error(e); cloudOn = false; Cloud.state.ready = true;
    if (S.profile) refreshStreak();
    render(); loadMotivation();
  });
} else {
  if (S.profile) refreshStreak();
  loadMotivation();
}
if (S.profile) prefetchNext(2500);

if ('serviceWorker' in navigator && location.protocol === 'https:') {
  navigator.serviceWorker.register('./sw.js').catch(() => {});
}
