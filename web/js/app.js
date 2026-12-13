import { T, setLang, getLang } from './i18n.js';
import * as D from './data.js';
import * as AI from './ai.js';

const $app = document.getElementById('app');
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

// =====================================================================
// Kalıcı durum
// =====================================================================
const STORE = 'linguapath-v1';
const defaultProgress = () => ({
  totalXP: 0, gems: 50, streak: 0, bestStreak: 0, lastGoalDay: null, streakFreezes: 1, days: {}, achievements: [],
  recentMistakes: [], tutorMessages: 0, writingsDone: 0, speakingDone: 0, perfectLessons: 0, lessonsCompleted: 0,
  motivationDay: null, motivationText: null, word: null,
});

function load() {
  try {
    const j = JSON.parse(localStorage.getItem(STORE));
    if (j) return { profile: j.profile || null, plan: j.plan || null, progress: { ...defaultProgress(), ...j.progress } };
  } catch { /* yok */ }
  return { profile: null, plan: null, progress: defaultProgress() };
}
let S = load();
const save = () => localStorage.setItem(STORE, JSON.stringify(S));

// =====================================================================
// Geçici arayüz durumu
// =====================================================================
const ui = {
  route: 'home',
  step: 0,
  draft: null,
  aiForm: null,
  lesson: null,
  chat: null,
  toast: null,
  busy: {},
  editing: null,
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
const minutesLeft = () => (goalMet() ? 0 : Math.max(0, goalMinutes() - minutesToday()));
const dailyProgress = () => (goalMet() ? 1 : Math.min(0.99, today().seconds / (goalMinutes() * 60)));
const currentStreak = () => ([dayKey(), dayOffset(-1)].includes(P().lastGoalDay) ? P().streak : 0);
const allLessons = () => (S.plan?.units || []).flatMap(u => u.lessons);
const nextLesson = () => allLessons().find(l => !l.completed) || null;
const target = () => D.TARGETS[S.profile?.target || 'en'];

function addActivity(xp, seconds, lessons) {
  const k = dayKey();
  const d = { ...today() };
  d.xp += xp; d.seconds += seconds; d.lessons += lessons;
  P().days[k] = d;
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
    toast(T(`❄️ Seri dondurucu kullanıldı, ${P().streak} günlük serin korundu!`, `❄️ Streak freeze used — your ${P().streak}-day streak is safe!`));
  } else {
    P().streak = 0;
  }
  save();
}

function checkAchievements() {
  const unlocked = [];
  for (const a of D.ACHIEVEMENTS) {
    if (!P().achievements.includes(a.id) && a.ok(P())) {
      P().achievements.push(a.id);
      P().gems += 20;
      unlocked.push(a);
    }
  }
  return unlocked;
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
  addActivity(xp, seconds, 1);
  const achievements = checkAchievements();
  save();
  return { xp, gems, accuracy, seconds, goalJustMet: !was && goalMet(), streak: currentStreak(), achievements };
}

function recordTutor(seconds, userMessages) {
  if (seconds < 20 && userMessages === 0) return;
  P().tutorMessages += userMessages;
  const was = goalMet();
  addActivity(Math.min(userMessages * 5, 60), Math.min(seconds, 1800), 0);
  const ach = checkAchievements();
  if (!was && goalMet()) toast(T('🎉 Günlük hedef tamamlandı!', '🎉 Daily goal complete!'));
  else if (ach[0]) toast(`🏆 ${ach[0].t()}`);
  save();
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
  recognizer = new SR();
  recognizer.lang = target().speech;
  recognizer.interimResults = true;
  recognizer.continuous = false;
  recognizer.onresult = e => { let t = ''; for (const r of e.results) t += r[0].transcript; onText(t); };
  recognizer.onerror = e => { if (e.error === 'not-allowed') toast(T('Mikrofon izni verilmedi.', 'Microphone permission denied.')); };
  recognizer.onend = () => { recognizer = null; onEnd(); };
  try { recognizer.start(); } catch { recognizer = null; return false; }
  return true;
}
function stopListening() { if (recognizer) { try { recognizer.stop(); } catch { /* */ } } }

// =====================================================================
// Metin karşılaştırma ve değerlendirme
// =====================================================================
const norm = s => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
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
      if (sim >= 0.75) return { correct: true, score: Math.round(sim * 100), feedback: T(`Telaffuzun anlaşılır! (%${Math.round(sim * 100)} eşleşme)`, `Clearly understood! (${Math.round(sim * 100)}% match)`) + (ex.explanation ? '\n' + ex.explanation : '') };
      return aiCheck(ex, said, 'speaking', sim >= 0.5);
    }
    case 'writing': return aiCheck(ex, r?.value || '', 'writing', true);
    default: return right;
  }
}

// =====================================================================
// Bildirim kutusu (toast)
// =====================================================================
let toastTimer = null;
function toast(msg) {
  ui.toast = msg;
  renderToast();
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { ui.toast = null; renderToast(); }, 3500);
}
function renderToast() {
  let el = document.getElementById('toast');
  if (!el) { el = document.createElement('div'); el.id = 'toast'; document.body.appendChild(el); }
  el.textContent = ui.toast || '';
  el.className = ui.toast ? 'show' : '';
}

// =====================================================================
// Ortak bileşenler
// =====================================================================
const ring = (p, size = 90, stroke = 10, cls = '') => {
  const r = (size - stroke) / 2, c = 2 * Math.PI * r;
  return `<svg class="ring ${cls}" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">
    <defs><linearGradient id="rg${cls}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="var(--ring-a)"/><stop offset="1" stop-color="var(--ring-b)"/></linearGradient></defs>
    <circle cx="${size / 2}" cy="${size / 2}" r="${r}" stroke-width="${stroke}" class="ring-bg"/>
    <circle cx="${size / 2}" cy="${size / 2}" r="${r}" stroke-width="${stroke}" stroke="url(#rg${cls})" stroke-linecap="round"
      stroke-dasharray="${c}" stroke-dashoffset="${c * (1 - Math.max(0.001, p))}" transform="rotate(-90 ${size / 2} ${size / 2})" class="ring-fg"/></svg>`;
};
const pill = (icon, value, cls) => `<span class="pill ${cls}">${icon} <b>${esc(value)}</b></span>`;
const speakBtn = (text, slow = false, size = '') => `<button class="speak ${size}" data-act="speak" data-text="${esc(text)}" ${slow ? 'data-slow="1"' : ''} aria-label="speak">${slow ? '🐢' : '🔊'}</button>`;

// =====================================================================
// ONBOARDING
// =====================================================================
const STEPS = ['welcome', 'target', 'goal', 'skills', 'level', 'daily', 'ai', 'generating', 'preview'];

function newDraft() {
  return { name: '', appLanguage: getLang(), target: null, goal: null, goalDetails: '', skills: [], level: null, dailyMinutes: 10, plan: null, planError: null };
}

function profileFromDraft(d) {
  return { name: d.name.trim(), appLanguage: d.appLanguage, target: d.target || D.APP_LANGS[d.appLanguage].targets[0], goal: d.goal || 'personal',
    goalDetails: d.goalDetails, skills: D.SKILL_ORDER.filter(s => d.skills.includes(s)), level: d.level || 'beginner', dailyMinutes: d.dailyMinutes,
    aiProvider: ui.aiForm.provider, aiModel: ui.aiForm.model };
}

function newAIForm(provider = 'claude', model) {
  return { provider, model: model || AI.PROVIDERS[provider].model, key: AI.keys.get(provider), testing: false, testMsg: null, testOk: false, reveal: false };
}

function canContinue() {
  const d = ui.draft;
  switch (STEPS[ui.step]) {
    case 'target': return !!d.target;
    case 'goal': return !!d.goal;
    case 'skills': return d.skills.length > 0;
    case 'level': return !!d.level;
    default: return true;
  }
}

function renderOnboarding() {
  if (!ui.draft) ui.draft = newDraft();
  if (!ui.aiForm) ui.aiForm = newAIForm();
  const step = STEPS[ui.step];
  const d = ui.draft;
  const header = !['welcome', 'generating', 'preview'].includes(step)
    ? `<div class="ob-head"><button class="icon-btn" data-act="obBack">‹</button><div class="bar"><div style="width:${(ui.step / 6) * 100}%"></div></div></div>` : '';
  let body = '';
  const title = (emoji, t, sub) => `<div class="step-title"><div class="emoji">${emoji}</div><h1>${t}</h1>${sub ? `<p class="muted">${sub}</p>` : ''}</div>`;

  switch (step) {
    case 'welcome':
      body = `<div class="welcome">
        <div class="hero-logo">🦉🌍</div>
        <h1 class="brand-title">LinguaPath</h1>
        <p class="muted center">${T('Amacına göre şekillenen, yapay zekâ destekli kişisel dil koçun.', 'Your AI-powered personal language coach, shaped around your goal.')}</p>
        <label class="lbl">${T('Uygulama dili', 'App language')}</label>
        <div class="row2">${Object.entries(D.APP_LANGS).map(([k, l]) => `
          <button class="sel ${d.appLanguage === k ? 'on' : ''}" data-act="obLang" data-v="${k}"><span class="big">${l.flag}</span> <b>${l.native}</b></button>`).join('')}</div>
        <label class="lbl">${T('Sana nasıl hitap edelim? (isteğe bağlı)', 'What should we call you? (optional)')}</label>
        <input class="field" data-input="draftName" value="${esc(d.name)}" placeholder="${T('Adın', 'Your name')}">
      </div>`;
      break;
    case 'target':
      body = title('🗺️', T('Hangi dili öğrenmek istiyorsun?', 'Which language do you want to learn?')) +
        D.APP_LANGS[d.appLanguage].targets.map(k => { const t = D.TARGETS[k]; return `
        <button class="sel wide ${d.target === k ? 'on' : ''}" data-act="obSet" data-k="target" data-v="${k}">
          <span class="flag">${t.flag}</span><span class="grow"><b class="lg">${t.name()}</b><small class="muted">${t.native} · ${t.hello}</small></span>${d.target === k ? '<span class="check">✓</span>' : ''}
        </button>`; }).join('');
      break;
    case 'goal': {
      const tn = d.target ? D.TARGETS[d.target].name() : '';
      body = title('🎯', T(`Neden ${tn} öğrenmek istiyorsun?`, `Why do you want to learn ${tn}?`), T('Programını tamamen buna göre hazırlayacağız.', "We'll build your whole program around this.")) +
        `<div class="grid2">${Object.entries(D.GOALS).map(([k, g]) => `
          <button class="sel tile ${d.goal === k ? 'on' : ''}" data-act="obSet" data-k="goal" data-v="${k}">
            <span class="big">${g.icon}</span><b>${g.title()}</b><small class="muted">${g.sub()}</small></button>`).join('')}</div>` +
        (d.goal ? `<label class="lbl">${T('Biraz daha anlatır mısın? (isteğe bağlı)', 'Tell us a bit more (optional)')}</label>
          <textarea class="field" rows="3" data-input="draftDetails" placeholder="${T("Ör. Haziran'da Roma'ya gidiyorum, restoranlarda rahat konuşmak istiyorum", 'e.g. Going to Rome in June, want to chat easily in restaurants')}">${esc(d.goalDetails)}</textarea>` : '');
      break;
    }
    case 'skills':
      body = title('🧩', T('Neleri geliştirmek istersin?', 'What do you want to improve?'), T('Birden fazla seçebilirsin.', 'You can pick more than one.')) +
        D.SKILL_ORDER.map(k => { const s = D.SKILLS[k]; const on = d.skills.includes(k); return `
        <button class="sel wide ${on ? 'on' : ''}" style="--c:${s.color}" data-act="obSkill" data-v="${k}">
          <span class="skill-ic" style="background:${s.color}">${s.icon}</span><span class="grow"><b>${s.title()}</b><small class="muted">${s.sub()}</small></span>
          <span class="box ${on ? 'on' : ''}">${on ? '✓' : ''}</span></button>`; }).join('') +
        `<button class="link center-block" data-act="obAllSkills">${T('Hepsini seç', 'Select all')}</button>`;
      break;
    case 'level': {
      const tn = d.target ? D.TARGETS[d.target].name() : '';
      body = title('📶', T(`${tn} seviyen ne?`, `What's your ${tn} level?`)) +
        Object.entries(D.LEVELS).map(([k, l]) => `
        <button class="sel wide ${d.level === k ? 'on' : ''}" data-act="obSet" data-k="level" data-v="${k}"><b class="cefr">${l.cefr}</b><span class="grow">${l.title()}</span></button>`).join('');
      break;
    }
    case 'daily':
      body = title('⏱️', T('Günlük hedefin ne olsun?', "What's your daily goal?"), T('Her gün en az bir ders + bu kadar dakika = seri devam eder.', 'At least one lesson + this many minutes a day keeps your streak alive.')) +
        D.DAILY_OPTIONS.map(o => `
        <button class="sel wide ${d.dailyMinutes === o.min ? 'on' : ''}" data-act="obDaily" data-v="${o.min}">
          <span class="big">${o.emoji}</span><b class="grow">${T(o.tr, o.en)}</b><span class="muted">${T(`${o.min} dk / gün`, `${o.min} min / day`)}</span></button>`).join('');
      break;
    case 'ai':
      body = title('🤖', T('Yapay zekânı bağla', 'Connect your AI'), T('Dersler, plan, sohbet partneri ve geri bildirimler kendi API anahtarınla çalışır.', 'Lessons, your plan, the conversation partner and feedback run on your own API key.')) + renderAIForm();
      break;
    case 'generating':
      body = `<div class="generating"><div class="spin-ring"><span>${d.target ? D.TARGETS[d.target].flag : '🌍'}</span></div>
        <h2>${T('Kişisel planın hazırlanıyor', 'Building your personal plan')}</h2>
        <p class="muted" id="genTip">${T('Amacını analiz ediyorum…', 'Analyzing your goal…')}</p></div>`;
      break;
    case 'preview': {
      const pl = d.plan;
      body = `<div class="emoji-xl">🎉</div><h1>${esc(pl.title)}</h1><p class="muted">${esc(pl.summary)}</p>
        ${d.planError ? `<div class="card warn">⚠️ ${T('Yapay zekâya ulaşılamadı, temel plan oluşturuldu:', "Couldn't reach the AI, created a basic plan:")} ${esc(d.planError)}</div>` : ''}
        ${pl.weeklyFocus?.length ? `<div class="card"><h3>${T('İlk haftalarda neler yapabileceksin', "What you'll be able to do soon")}</h3>${pl.weeklyFocus.map(f => `<div class="li">✅ ${esc(f)}</div>`).join('')}</div>` : ''}
        ${pl.units.map((u, i) => `<div class="card"><div class="kicker">${T(`ÜNİTE ${i + 1}`, `UNIT ${i + 1}`)}</div><h3>${esc(u.title)}</h3>
          ${u.description ? `<p class="muted sm">${esc(u.description)}</p>` : ''}
          ${u.lessons.map(l => `<div class="li"><span>${D.SKILLS[l.skill].icon}</span> <span class="grow">${esc(l.title)}</span><span class="muted sm">${l.estimatedMinutes}'</span></div>`).join('')}</div>`).join('')}`;
      break;
    }
  }

  const footerText = { welcome: T('Başlayalım', "Let's start"), ai: ui.aiForm.key ? T('Planımı oluştur ✨', 'Create my plan ✨') : T('Şimdilik atla', 'Skip for now'),
    preview: T('Hadi başlayalım! 🚀', "Let's go! 🚀") }[step] || T('Devam', 'Continue');
  const footer = step === 'generating' ? '' : `<div class="footer"><button class="chunky ${step === 'preview' ? 'green' : ''}" data-act="obNext" ${canContinue() ? '' : 'disabled'}>${footerText}</button></div>`;
  return `<div class="onboarding">${header}<div class="ob-body">${body}</div>${footer}</div>`;
}

async function runGeneration() {
  const tips = [T('Seviyene uygun konuları seçiyorum…', 'Picking topics for your level…'), T('Becerilerine göre dersleri dağıtıyorum…', 'Distributing lessons across your skills…'),
    T('Gerçek hayattan senaryolar ekliyorum…', 'Adding real-life scenarios…'), T('Son rötuşlar…', 'Final touches…')];
  let i = 0;
  const timer = setInterval(() => { const el = document.getElementById('genTip'); if (el && i < tips.length) el.textContent = tips[i++]; }, 2200);
  const prof = profileFromDraft(ui.draft);
  try {
    ui.draft.plan = await AI.generatePlan(prof);
    ui.draft.planError = null;
  } catch (e) {
    ui.draft.plan = D.fallbackPlan(prof);
    ui.draft.planError = e.message;
  }
  clearInterval(timer);
  ui.step = STEPS.indexOf('preview');
  render();
}

// =====================================================================
// Yapay zekâ ayar formu (onboarding + ayarlar)
// =====================================================================
function renderAIForm() {
  const f = ui.aiForm;
  const pr = AI.PROVIDERS[f.provider];
  return `<div class="ai-form">
    <div class="row3">${Object.entries(AI.PROVIDERS).map(([k, v]) => `
      <button class="sel tile center ${f.provider === k ? 'on' : ''}" data-act="aiProvider" data-v="${k}"><span class="big">${v.icon}</span><b>${v.name}</b><small class="muted">${v.company}</small></button>`).join('')}</div>
    <label class="lbl">${T('Model', 'Model')}</label>
    <input class="field mono" list="models" data-input="aiModel" value="${esc(f.model)}" placeholder="${pr.model}">
    <datalist id="models">${pr.models.map(m => `<option value="${m}">`).join('')}</datalist>
    <label class="lbl">${T('API anahtarı', 'API key')}</label>
    <div class="key-row"><input class="field mono" type="${f.reveal ? 'text' : 'password'}" autocomplete="off" data-input="aiKey" value="${esc(f.key)}" placeholder="${pr.placeholder}">
      <button class="icon-btn" data-act="aiReveal">${f.reveal ? '🙈' : '👁️'}</button></div>
    <a class="link sm" href="${pr.keyUrl}" target="_blank" rel="noopener">↗ ${T(`${pr.company} anahtarı nasıl alınır?`, `Get a ${pr.company} key`)}</a>
    <p class="muted xs">${T(`Anahtarın yalnızca bu tarayıcıda saklanır ve sadece ${pr.company}'e istek gönderirken kullanılır. Ortak bilgisayarlarda kullanma.`, `Your key is stored only in this browser and only sent to ${pr.company}. Don't use it on shared computers.`)}</p>
    <button class="btn" data-act="aiTest" ${f.key && !f.testing ? '' : 'disabled'}>${f.testing ? '⏳' : '⚡️'} ${T('Bağlantıyı test et', 'Test connection')}</button>
    ${f.testMsg ? `<p class="${f.testOk ? 'ok' : 'err'} sm">${f.testOk ? '✅' : '⚠️'} ${esc(f.testMsg)}</p>` : ''}
  </div>`;
}

// =====================================================================
// ANA SAYFA
// =====================================================================
function greeting() {
  const h = new Date().getHours();
  const n = S.profile.name ? `, ${S.profile.name}` : '';
  if (h >= 5 && h < 12) return T(`Günaydın${n}! ☀️`, `Good morning${n}! ☀️`);
  if (h >= 12 && h < 18) return T(`İyi günler${n}! 👋`, `Good afternoon${n}! 👋`);
  return T(`İyi akşamlar${n}! 🌙`, `Good evening${n}! 🌙`);
}

function renderHome() {
  const next = nextLesson();
  const top = `<div class="topbar"><span class="flag-lg">${target().flag}</span><span class="grow"></span>
    ${pill('🔥', currentStreak(), goalMet() ? 'flame' : 'gray')}${pill('💎', P().gems, 'gem')}${pill('⚡️', P().totalXP, 'gold')}</div>`;

  const daily = `<div class="card daily">
    <div class="ring-wrap">${ring(dailyProgress(), 92, 11, 'd')}<div class="ring-center">${goalMet() ? '<span class="ok xl">✓</span>' : `<b>${minutesToday()}</b><small>/${goalMinutes()} ${T('dk', 'min')}</small>`}</div></div>
    <div class="grow"><h3>${greeting()}</h3><p class="muted sm">${esc(P().motivationText || D.dailyMotivation(S.profile))}</p>
      ${goalMet() ? `<p class="ok sm"><b>✅ ${T('Bugünkü hedef tamam!', "Today's goal done!")}</b></p>` : ''}</div></div>`;

  const cont = next ? `<div class="continue">
    <div class="row"><span class="tag">${D.SKILLS[next.skill].icon} ${D.SKILLS[next.skill].title()}</span><span class="grow"></span><span class="sm">⏱ ${next.estimatedMinutes} ${T('dk', 'min')}</span></div>
    <h2>${esc(next.title)}</h2>${next.objectives?.length ? `<p class="sm op">${esc(next.objectives.slice(0, 2).join(' · '))}</p>` : ''}
    <button class="chunky white" data-act="startLesson" data-id="${next.id}">${T('Derse başla', 'Start lesson')}</button></div>` : '';

  let path = '';
  let idx = 0;
  const nextId = next?.id;
  const colors = ['#6b4df2', '#26a68c', '#f2734d', '#408cf2'];
  for (const [ui_, u] of (S.plan?.units || []).entries()) {
    const done = u.lessons.filter(l => l.completed).length;
    path += `<div class="unit" style="background:${colors[ui_ % 4]}"><div class="kicker">${T(`ÜNİTE ${ui_ + 1}`, `UNIT ${ui_ + 1}`)}</div><h3>${esc(u.title)}</h3>
      ${u.description ? `<p class="sm op">${esc(u.description)}</p>` : ''}<div class="ubar"><div style="width:${(done / Math.max(1, u.lessons.length)) * 100}%"></div></div></div>`;
    for (const l of u.lessons) {
      const current = l.id === nextId;
      const locked = !l.completed && !current;
      const x = Math.sin(idx++ * 0.9) * 70;
      path += `<div class="node-wrap" style="transform:translateX(${x}px)">
        ${current ? `<div class="start-bubble" style="color:${D.SKILLS[l.skill].color}">${T('BAŞLA', 'START')}</div>` : ''}
        <button class="node ${l.completed ? 'done' : ''} ${current ? 'current' : ''} ${locked ? 'locked' : ''}" style="--c:${D.SKILLS[l.skill].color}" data-act="${locked ? 'lockedNode' : 'startLesson'}" data-id="${l.id}">
          ${l.completed ? '✓' : locked ? '🔒' : D.SKILLS[l.skill].icon}</button>
        <div class="node-title ${locked ? 'muted' : ''}">${esc(l.title)}</div></div>`;
    }
  }

  const remaining = allLessons().filter(l => !l.completed).length;
  let extend = '';
  if (S.plan && !next) {
    extend = `<div class="card center"><div class="emoji-xl">🏆</div><h3>${T('Planı bitirdin!', 'You finished the plan!')}</h3>
      <p class="muted sm">${T('Öğrendiklerine ve hatalarına göre yeni üniteler oluşturalım.', "Let's create new units based on what you learned and your mistakes.")}</p>
      <button class="chunky" data-act="extendPlan" ${ui.busy.extend ? 'disabled' : ''}>${ui.busy.extend ? '⏳' : T('Yeni üniteler oluştur ✨', 'Create new units ✨')}</button></div>`;
  } else if (S.plan && remaining <= 3) {
    extend = `<button class="btn center-block" data-act="extendPlan" ${ui.busy.extend ? 'disabled' : ''}>➕ ${ui.busy.extend ? T('Oluşturuluyor…', 'Creating…') : T('Planı uzat (+2 ünite)', 'Extend plan (+2 units)')}</button>`;
  }

  return `${top}${daily}${cont}<div class="path">${path}</div>${extend}`;
}

// =====================================================================
// PRATİK
// =====================================================================
function renderPractice() {
  const p = S.profile;
  return `<h1 class="page-title">${T('Pratik', 'Practice')}</h1>
    <h2>🤖 ${T('Yapay zekâ sohbet partneri', 'AI conversation partner')}</h2>
    <p class="muted sm">${T('Amacına uygun gerçek hayat senaryolarında konuş. Hatalarını anında düzeltir.', 'Talk through real-life scenarios for your goal. Get instant corrections.')}</p>
    <button class="free-chat" data-act="openChat" data-id="free"><span class="big">💬</span><span class="grow"><b>${T('Serbest sohbet', 'Free conversation')}</b><small>${T('İstediğin her şey hakkında konuş', 'Talk about anything you like')}</small></span>›</button>
    <div class="grid2">${D.scenarios(p.goal).map(s => `<button class="card tile-btn" data-act="openChat" data-id="${s.id}"><span class="big">${s.emoji}</span><b>${esc(s.title)}</b></button>`).join('')}</div>
    <h2>⚡️ ${T('Hızlı beceri antrenmanı', 'Quick skill workout')}</h2>
    <div class="grid2">${D.SKILL_ORDER.map(k => `<button class="card tile-btn row" data-act="quick" data-v="${k}"><span class="skill-ic" style="background:${D.SKILLS[k].color}">${D.SKILLS[k].icon}</span><b>${D.SKILLS[k].title()}</b></button>`).join('')}</div>
    ${P().recentMistakes.length ? `<h2>🔁 ${T('Hata tekrarı', 'Mistake review')}</h2>
      <button class="card tile-btn row" data-act="review"><span class="big">🔄</span><span class="grow"><b>${T(`${P().recentMistakes.length} hatanı tekrar et`, `Review ${P().recentMistakes.length} mistakes`)}</b><small class="muted">${T('Zayıf noktalarına özel yeni alıştırmalar', 'Fresh exercises targeting your weak spots')}</small></span>›</button>` : ''}`;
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
  const xp = P().totalXP, lvl = D.levelFor(xp), p = S.profile;
  const days = [];
  const fmt = new Intl.DateTimeFormat(getLang() === 'tr' ? 'tr-TR' : 'en-US', { weekday: 'short' });
  for (let i = 6; i >= 0; i--) { const d = new Date(); d.setDate(d.getDate() - i); const log = P().days[dayKey(d)] || { xp: 0, seconds: 0 }; days.push({ label: fmt.format(d), xp: log.xp, min: Math.floor(log.seconds / 60), today: i === 0 }); }
  const max = Math.max(10, ...days.map(d => d.xp));
  const tile = (icon, v, l) => `<div class="card stat"><span>${icon}</span><b>${v}</b><small class="muted">${l}</small></div>`;
  return `<h1 class="page-title">${T('İlerleme', 'Progress')}</h1>
    <div class="card row gap">
      <div class="ring-wrap">${ring(D.levelProgress(xp), 86, 10, 'l')}<div class="ring-center"><small>${T('SEVİYE', 'LEVEL')}</small><b class="xl">${lvl}</b></div></div>
      <div class="grow"><h3>${target().flag} ${target().name()} · ${D.LEVELS[p.level].cefr}</h3><p class="muted sm">${D.GOALS[p.goal].icon} ${D.GOALS[p.goal].title()}</p>
      <p class="muted xs">${T(`Sonraki seviyeye ${D.xpForLevel(lvl + 1) - xp} XP`, `${D.xpForLevel(lvl + 1) - xp} XP to next level`)}</p></div></div>
    <div class="grid3">
      ${tile('🔥', currentStreak(), T('Günlük seri', 'Day streak'))}${tile('👑', P().bestStreak, T('En iyi seri', 'Best streak'))}${tile('⚡️', xp, T('Toplam XP', 'Total XP'))}
      ${tile('📘', P().lessonsCompleted, T('Ders', 'Lessons'))}${tile('⭐️', P().perfectLessons, T('Hatasız', 'Flawless'))}${tile('💬', P().tutorMessages, T('Sohbet mesajı', 'Chat messages'))}</div>
    <div class="card"><h3>${T('Son 7 gün', 'Last 7 days')}</h3>
      <div class="chart">${days.map(d => `<div class="col"><small class="muted">${d.xp || ''}</small><div class="barv ${d.today ? 'today' : ''}" style="height:${(d.xp / max) * 120 + 4}px"></div><small>${d.label}</small></div>`).join('')}</div>
      <p class="muted xs">${T(`Bu hafta: ${days.reduce((a, d) => a + d.xp, 0)} XP · ${days.reduce((a, d) => a + d.min, 0)} dk`, `This week: ${days.reduce((a, d) => a + d.xp, 0)} XP · ${days.reduce((a, d) => a + d.min, 0)} min`)}</p></div>
    <div class="card"><div class="row"><h3 class="grow">${T('Mağaza', 'Shop')}</h3>${pill('💎', P().gems, 'gem')}</div>
      <div class="row gap"><span class="big">🧊</span><span class="grow"><b>${T(`Seri dondurucu (${P().streakFreezes}/3)`, `Streak freeze (${P().streakFreezes}/3)`)}</b><br><small class="muted">${T('Bir gün kaçırırsan serin otomatik korunur.', 'Protects your streak if you miss a day.')}</small></span>
      <button class="btn gem" data-act="buyFreeze">100 💎</button></div></div>
    <div class="card"><h3>${T('Rozetler', 'Badges')}</h3><div class="badges">${D.ACHIEVEMENTS.map(a => { const on = P().achievements.includes(a.id); return `
      <div class="badge ${on ? 'on' : ''}"><span>${a.icon}</span><b>${a.t()}</b><small class="muted">${a.d()}</small></div>`; }).join('')}</div></div>`;
}

// =====================================================================
// AYARLAR
// =====================================================================
function renderSettings() {
  const p = S.profile;
  if (ui.editing === 'ai') {
    return `<button class="link" data-act="settingsBack">‹ ${T('Ayarlar', 'Settings')}</button><h1 class="page-title">${T('Yapay zekâ', 'AI')}</h1>
      ${renderAIForm()}<div class="footer-inline"><button class="chunky" data-act="aiSave">${T('Kaydet', 'Save')}</button></div>`;
  }
  if (ui.editing === 'learning') {
    const e = ui.editProfile;
    const opt = (v, cur, label) => `<option value="${v}" ${v === cur ? 'selected' : ''}>${esc(label)}</option>`;
    return `<button class="link" data-act="settingsBack">‹ ${T('Ayarlar', 'Settings')}</button><h1 class="page-title">${T('Dil ve amaç', 'Language & goal')}</h1>
      <div class="card form">
        <label class="lbl">${T('Öğrenilen dil', 'Learning')}</label>
        <select class="field" data-input="ep:target">${D.APP_LANGS[e.appLanguage].targets.map(k => opt(k, e.target, `${D.TARGETS[k].flag} ${D.TARGETS[k].name()}`)).join('')}</select>
        <label class="lbl">${T('Seviye', 'Level')}</label>
        <select class="field" data-input="ep:level">${Object.entries(D.LEVELS).map(([k, l]) => opt(k, e.level, `${l.cefr} · ${l.title()}`)).join('')}</select>
        <label class="lbl">${T('Amaç', 'Goal')}</label>
        <select class="field" data-input="ep:goal">${Object.entries(D.GOALS).map(([k, g]) => opt(k, e.goal, `${g.icon} ${g.title()}`)).join('')}</select>
        <textarea class="field" rows="3" data-input="ep:goalDetails" placeholder="${T('Amacını kendi cümlelerinle anlat', 'Describe your goal in your own words')}">${esc(e.goalDetails)}</textarea>
        <label class="lbl">${T('Beceriler', 'Skills')}</label>
        <div class="grid2">${D.SKILL_ORDER.map(k => `<button class="sel ${e.skills.includes(k) ? 'on' : ''}" data-act="epSkill" data-v="${k}">${D.SKILLS[k].icon} ${D.SKILLS[k].title()}</button>`).join('')}</div>
        <label class="lbl">${T('Günlük hedef', 'Daily goal')}</label>
        <div class="seg">${[5, 10, 15, 20, 30].map(m => `<button class="${e.dailyMinutes === m ? 'on' : ''}" data-act="epDaily" data-v="${m}">${m}</button>`).join('')}</div>
      </div>
      <div class="footer-inline"><button class="chunky" data-act="epSave">${T('Kaydet ve planımı güncelle', 'Save and update my plan')}</button></div>
      <p class="muted xs center">${T('Dil, amaç, seviye veya beceriler değişirse yapay zekâ sana yeni bir plan hazırlar.', 'If language, goal, level or skills change, the AI builds you a new plan.')}</p>`;
  }
  const hasKey = !!AI.keys.get(p.aiProvider);
  const row = (act, label, value) => `<button class="srow" data-act="${act}"><span class="grow">${label}</span><span class="muted">${esc(value)}</span> ›</button>`;
  return `<h1 class="page-title">${T('Ayarlar', 'Settings')}</h1>
    <div class="group-title">${T('Öğrenme', 'Learning')}</div>
    <div class="group">${row('editLearning', T('Dil ve amaç', 'Language & goal'), `${target().flag} ${D.GOALS[p.goal].title()}`)}
      <div class="srow"><span class="grow">${T('Seviye', 'Level')}</span><span class="muted">${D.LEVELS[p.level].cefr}</span></div>
      <div class="srow"><span class="grow">${T('Günlük hedef', 'Daily goal')}</span><span class="muted">${T(`${p.dailyMinutes} dk`, `${p.dailyMinutes} min`)}</span></div>
      <button class="srow" data-act="regenPlan" ${ui.busy.regen ? 'disabled' : ''}><span class="grow">🪄 ${T('Planı yeniden oluştur', 'Regenerate plan')}</span>${ui.busy.regen ? '⏳' : ''}</button></div>
    <div class="group-title">${T('Yapay zekâ', 'AI')}</div>
    <div class="group">${row('editAI', T('Sağlayıcı', 'Provider'), `${AI.PROVIDERS[p.aiProvider].name} · ${p.aiModel}`)}</div>
    ${hasKey ? '' : `<p class="err xs">⚠️ ${T('API anahtarı eklenmemiş. Dersler için gerekli.', 'No API key yet. Required for lessons.')}</p>`}
    <div class="group-title">${T('Uygulama dili', 'App language')}</div>
    <div class="seg">${Object.entries(D.APP_LANGS).map(([k, l]) => `<button class="${p.appLanguage === k ? 'on' : ''}" data-act="setAppLang" data-v="${k}">${l.flag} ${l.native}</button>`).join('')}</div>
    <div class="group-title">${T('Uygulama gibi kullan', 'Use it like an app')}</div>
    <div class="card sm">${T('📱 iPhone: Safari\'de Paylaş → <b>Ana Ekrana Ekle</b>. Android/Chrome: menü → <b>Uygulamayı yükle</b>. Böylece tam ekran açılır.', '📱 iPhone: in Safari tap Share → <b>Add to Home Screen</b>. Android/Chrome: menu → <b>Install app</b>. It then opens full screen.')}</div>
    <div class="group-title">${T('Veri', 'Data')}</div>
    <div class="group">
      <button class="srow" data-act="exportData"><span class="grow">⬇️ ${T('İlerlememi dışa aktar', 'Export my progress')}</span></button>
      <label class="srow"><span class="grow">⬆️ ${T('İlerleme içe aktar', 'Import progress')}</span><input type="file" accept="application/json" data-input="importData" hidden></label>
      <button class="srow danger" data-act="resetAll"><span class="grow">${T('Tüm verileri sıfırla', 'Reset all data')}</span></button></div>
    <p class="muted xs center">LinguaPath Web · ${T('Verilerin yalnızca bu tarayıcıda saklanır.', 'Your data is stored only in this browser.')}</p>`;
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
    L.content = await AI.generateLesson(L.spec, S.profile, P().recentMistakes);
    if (L.content.vocabulary.length) { P().word = L.content.vocabulary[Math.floor(Math.random() * L.content.vocabulary.length)]; save(); }
    L.phase = 'intro';
  } catch (e) {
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
const canCheck = () => { const ex = lessonEx(); return ex.type === 'grammarTip' || !responseEmpty(ui.lesson.response); };

function renderLesson() {
  const L = ui.lesson;
  const sk = D.SKILLS[L.spec.skill];
  if (L.phase === 'loading') {
    const tips = [T('💡 Her gün az ama düzenli çalışmak, haftada bir uzun çalışmaktan daha etkilidir.', '💡 A little every day beats one long session a week.'),
      T('💡 Yeni kelimeleri sesli tekrar etmek hafızaya yerleşmelerini hızlandırır.', '💡 Repeating new words out loud helps them stick.'),
      T('💡 Hata yapmak öğrenmenin en hızlı yolu — hatalarını sonra tekrar edeceğiz.', "💡 Mistakes are the fastest way to learn — we'll review yours."),
      T('💡 Öğrendiğin bir cümleyi bugün gerçek hayatta kullanmayı dene!', '💡 Try using a sentence you learn today in real life!')];
    return `<div class="lesson center-col"><div class="grow"></div><div class="bounce" style="background:${sk.color}22">${sk.icon}</div>
      <h2 class="center">${esc(L.spec.title)}</h2><p class="muted">⏳ ${target().flag} ${T('Dersin sana özel hazırlanıyor…', 'Preparing your personal lesson…')}</p>
      <div class="grow"></div><div class="card sm center">${tips[Math.floor(Math.random() * tips.length)]}</div></div>`;
  }
  if (L.phase === 'failed') {
    return `<div class="lesson center-col"><div class="grow"></div><div class="emoji-xl">😵‍💫</div><h2>${T('Ders hazırlanamadı', "Couldn't prepare the lesson")}</h2>
      <p class="muted center">${esc(L.error)}</p><div class="grow"></div>
      <button class="chunky" data-act="retryLesson">${T('Tekrar dene', 'Try again')}</button><button class="link" data-act="closeLesson">${T('Kapat', 'Close')}</button></div>`;
  }
  if (L.phase === 'intro') {
    const c = L.content;
    return `<div class="lesson"><div class="lesson-top"><button class="icon-btn" data-act="closeLesson">✕</button></div>
      <div class="lesson-body"><span class="tag solid" style="background:${sk.color}">${sk.icon} ${sk.title()}</span>
        <h1>${esc(L.spec.title)}</h1>${c.intro ? `<p class="muted">${esc(c.intro)}</p>` : ''}
        ${c.vocabulary.length ? `<h3>${T('Bu dersin kelimeleri', 'Words in this lesson')}</h3>${c.vocabulary.map(v => `
          <div class="card vocab">${speakBtn(v.word)}<div class="grow"><b>${esc(v.word)}</b><div class="muted sm">${esc(v.meaning)}</div>${v.example ? `<div class="muted xs"><i>${esc(v.example)}</i></div>` : ''}</div></div>`).join('')}` : ''}
        <p class="muted sm">📋 ${T(`${c.exercises.length} alıştırma · ~${L.spec.estimatedMinutes} dk`, `${c.exercises.length} exercises · ~${L.spec.estimatedMinutes} min`)}</p></div>
      <div class="footer"><button class="chunky" style="--btn:${sk.color}" data-act="beginLesson">${T('Başla', 'Start')}</button></div></div>`;
  }
  if (L.phase === 'done') return renderFinished(L.reward);

  const ex = lessonEx();
  const total = L.content.exercises.length;
  const frac = (L.index + (L.check && L.check !== 'checking' ? 1 : 0)) / total;
  const locked = !!L.check;
  let bottom;
  if (!L.check || L.check === 'checking') {
    bottom = `<div class="footer"><button class="chunky green" id="checkBtn" data-act="check" ${canCheck() && !L.check ? '' : 'disabled'}>
      ${L.check === 'checking' ? '⏳' : ex.type === 'grammarTip' ? T('Anladım', 'Got it') : T('Kontrol et', 'Check')}</button></div>`;
  } else {
    bottom = renderFeedback(L.check);
  }
  return `<div class="lesson"><div class="lesson-top"><button class="icon-btn" data-act="quitLesson">✕</button>
      <div class="bar green"><div style="width:${Math.max(4, frac * 100)}%"></div></div>${L.combo >= 2 ? `<span class="combo">🔥 ${L.combo}</span>` : ''}</div>
    <div class="lesson-body" id="exBody">${renderExercise(ex, locked)}</div>${bottom}</div>`;
}

const KIND = {
  grammarTip: ['💡', () => T('GRAMER İPUCU', 'GRAMMAR TIP')], multipleChoice: ['☑️', () => T('ÇOKTAN SEÇMELİ', 'MULTIPLE CHOICE')],
  translate: ['🔤', () => T('ÇEVİRİ', 'TRANSLATE')], fillBlank: ['✏️', () => T('BOŞLUK DOLDURMA', 'FILL THE BLANK')],
  reorder: ['🔀', () => T('CÜMLE KUR', 'BUILD THE SENTENCE')], reading: ['📖', () => T('OKUMA', 'READING')],
  listening: ['👂', () => T('DİNLEME', 'LISTENING')], speaking: ['🎤', () => T('KONUŞMA', 'SPEAKING')], writing: ['✍️', () => T('YAZMA', 'WRITING')],
};

function promptCard(text, speakable = true) {
  return `<div class="card prompt">${speakable ? speakBtn(text.replace(/___/g, '…')) : ''}<div class="grow lg">${esc(text)}</div></div>`;
}

function renderExercise(ex, locked) {
  const L = ui.lesson;
  const r = L.response;
  const dis = locked ? 'disabled' : '';
  const head = ex.type === 'grammarTip' ? '' : `<div class="kind">${KIND[ex.type][0]} ${KIND[ex.type][1]()}</div><h2 class="instr">${esc(ex.instruction)}</h2>`;
  const choices = (options, fill) => {
    const sel = r?.type === 'choice' ? r.value : null;
    const shown = fill && sel ? ex.prompt.replace('___', `【${sel}】`) : ex.prompt;
    return (ex.prompt ? promptCard(shown, fill && !sel) : '') + options.map((o, i) => `
      <button class="sel wide choice ${sel === o ? 'on' : ''}" data-act="choose" data-i="${i}" ${dis}><span class="num">${i + 1}</span><span class="grow">${esc(o)}</span></button>`).join('');
  };
  const textArea = (ph, rows = 3) => `<textarea class="field answer" rows="${rows}" data-input="answer" placeholder="${ph}" ${dis} autocapitalize="sentences" autocomplete="off" spellcheck="false">${esc(r?.value || '')}</textarea>`;

  let body = '';
  switch (ex.type) {
    case 'grammarTip':
      body = `<h2>💡 ${esc(ex.instruction || T('Gramer ipucu', 'Grammar tip'))}</h2><div class="tip">${esc(ex.prompt.replace(/\\n/g, '\n'))}</div>${ex.explanation ? `<p class="muted">${esc(ex.explanation)}</p>` : ''}`;
      break;
    case 'multipleChoice': body = choices(ex.options || [], false); break;
    case 'fillBlank': body = ex.options?.length ? choices(ex.options, true) : promptCard(ex.prompt) + textArea(T('Boşluğu doldur', 'Fill in the blank'), 2); break;
    case 'translate': body = promptCard(ex.prompt) + textArea(T('Çevirini yaz', 'Type your translation')); break;
    case 'reorder': {
      const words = ex.words || [];
      body = `<div class="card lg">${esc(ex.prompt)}</div>
        <div class="answer-line">${L.picked.map(i => `<button class="chip" data-act="unpick" data-i="${i}" ${dis}>${esc(words[i])}</button>`).join('')}</div>
        <div class="bank">${words.map((w, i) => L.picked.includes(i) ? `<span class="chip ghost">${esc(w)}</span>` : `<button class="chip" data-act="pick" data-i="${i}" ${dis}>${esc(w)}</button>`).join('')}</div>`;
      break;
    }
    case 'reading':
      body = `<div class="card passage"><div class="row gap">${speakBtn(ex.passage)}${speakBtn(ex.passage, true)}</div><p>${esc(ex.passage)}</p></div>` +
        (ex.questions || []).map((q, qi) => `<h3>${qi + 1}. ${esc(q.question)}</h3>${(q.options || []).map((o, oi) => `
          <button class="sel wide ${L.answers[qi] === o ? 'on' : ''}" data-act="readAns" data-q="${qi}" data-i="${oi}" ${dis}>${esc(o)}</button>`).join('')}`).join('');
      break;
    case 'listening':
      body = `<div class="listen">${speakBtn(ex.prompt, false, 'xl')}${speakBtn(ex.prompt, true, 'md')}</div>${textArea(T(`Duyduğunu ${target().name()} yaz`, `Type what you hear in ${target().name()}`), 2)}`;
      break;
    case 'speaking':
      body = promptCard(ex.prompt) + `<div class="mic-wrap"><button class="mic ${L.listening ? 'rec' : ''}" data-act="mic" ${dis}>${L.listening ? '⏹' : '🎤'}</button>
        <p class="muted sm">${L.listening ? T('Dinliyorum… bitince durdur', 'Listening… tap to stop') : SR ? T('Mikrofona dokun ve konuş', 'Tap the mic and speak') : T('Bu tarayıcıda mikrofon yok — cevabını yaz', 'No speech recognition here — type your answer')}</p></div>
        ${SR ? (L.transcript ? `<div class="card"><small class="muted">${T('Algılanan:', 'Heard:')}</small><div id="transcript"><b>${esc(L.transcript)}</b></div></div>` : '<div id="transcript"></div>') : textArea(T('Cevabını yaz', 'Type your answer'), 2)}
        ${locked ? '' : `<button class="link center-block" data-act="skipSpeak">${T('Şu an konuşamıyorum', "Can't speak right now")}</button>`}`;
      break;
    case 'writing':
      body = `<div class="card">${esc(ex.prompt)}</div>${textArea(T('Buraya yaz…', 'Write here…'), 7)}
        <div class="row muted xs"><span class="grow" id="wc">${wordCount(r?.value)} ${T('kelime', 'words')}</span><span>✨ ${T('Yapay zekâ değerlendirecek', 'AI will review it')}</span></div>`;
      break;
  }
  return head + body;
}
const wordCount = s => String(s || '').trim().split(/\s+/).filter(Boolean).length;

function renderFeedback(res) {
  const titles = res.correct ? [T('Harika!', 'Awesome!'), T('Mükemmel!', 'Perfect!'), T('Süpersin!', 'Great job!'), T('Aynen böyle!', 'Nailed it!')] : [T('Neredeyse!', 'Not quite!')];
  const title = titles[Math.floor(Math.random() * titles.length)];
  return `<div class="feedback ${res.correct ? 'good' : 'bad'}">
    <div class="row"><b class="fb-title">${res.correct ? '✅' : '❌'} ${title}</b><span class="grow"></span>${res.score != null ? `<b>${res.score}/100</b>` : ''}</div>
    <div class="fb-body">
      ${res.correctAnswer ? `<div><small><b>${T('Doğru cevap:', 'Correct answer:')}</b></small><div class="row gap"><b class="grow">${esc(res.correctAnswer)}</b>${speakBtn(res.correctAnswer, false, 'sm')}</div></div>` : ''}
      ${res.corrected ? `<div><small><b>${T('Düzeltilmiş hali:', 'Corrected version:')}</b></small><div>${esc(res.corrected)}</div></div>` : ''}
      ${res.feedback ? `<div class="fb-text">${esc(res.feedback)}</div>` : ''}
    </div>
    <button class="chunky ${res.correct ? 'green' : 'red'}" data-act="nextEx">${T('Devam', 'Continue')}</button></div>`;
}

function renderFinished(rw) {
  const tile = (title, val, cls) => `<div class="rtile ${cls}"><small>${title}</small><b>${val}</b></div>`;
  return `<div class="lesson center-col finished"><canvas id="confetti"></canvas><div class="grow"></div>
    <div class="emoji-xl pop">${rw.goalJustMet ? '🔥' : '🎉'}</div>
    <h1 class="brand-title">${T('Ders tamamlandı!', 'Lesson complete!')}</h1>
    <p class="muted center">${D.afterLesson(rw.accuracy, S.profile.goal)}</p>
    <div class="row3">${tile('XP', `⚡️ +${rw.xp}`, 'gold')}${tile(T('Doğruluk', 'Accuracy'), `🎯 ${T('%' + Math.round(rw.accuracy * 100), Math.round(rw.accuracy * 100) + '%')}`, 'green')}${tile(T('Süre', 'Time'), `⏱ ${Math.max(1, Math.round(rw.seconds / 60))} ${T('dk', 'min')}`, 'blue')}</div>
    ${rw.goalJustMet ? `<div class="goal-banner"><b>${T('Günlük hedef tamamlandı!', 'Daily goal complete!')}</b><br>🔥 ${T(`${rw.streak} günlük seri`, `${rw.streak}-day streak`)}</div>` : ''}
    ${rw.achievements.map(a => `<div class="card row gap"><span class="big">${a.icon}</span><span class="grow"><b>${T('Yeni rozet:', 'New badge:')} ${a.t()}</b><br><small class="muted">${a.d()}</small></span><b>+20 💎</b></div>`).join('')}
    <p class="gem-text">+${rw.gems} 💎</p><div class="grow"></div>
    <button class="chunky green" data-act="closeLesson">${T('Devam', 'Continue')}</button></div>`;
}

function confetti() {
  const c = document.getElementById('confetti');
  if (!c) return;
  const ctx = c.getContext('2d');
  const W = (c.width = innerWidth), H = (c.height = innerHeight);
  const colors = ['#6b4df2', '#f25999', '#ffc733', '#2ebd66', '#33b3f2', '#ff8c1a'];
  const ps = Array.from({ length: 110 }, () => ({ x: Math.random() * W, y: -20 - Math.random() * H * 0.5, vy: 2 + Math.random() * 3, vx: -1 + Math.random() * 2,
    s: 6 + Math.random() * 6, r: Math.random() * 6, vr: -0.2 + Math.random() * 0.4, c: colors[Math.floor(Math.random() * colors.length)] }));
  const start = performance.now();
  (function frame(t) {
    if (!document.body.contains(c)) return;
    ctx.clearRect(0, 0, W, H);
    for (const p of ps) {
      p.x += p.vx; p.y += p.vy; p.r += p.vr;
      ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(p.r); ctx.fillStyle = p.c; ctx.fillRect(-p.s / 2, -p.s / 4, p.s, p.s / 2); ctx.restore();
    }
    if (t - start < 5000) requestAnimationFrame(frame); else ctx.clearRect(0, 0, W, H);
  })(start);
}

async function doCheck() {
  const L = ui.lesson;
  const ex = lessonEx();
  if (ex.type === 'grammarTip') return nextExercise();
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
  if (navigator.vibrate) navigator.vibrate(res.correct ? 20 : [30, 40, 30]);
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
  recordTutor(Math.round((Date.now() - c.started) / 1000), c.userCount);
  render();
}

async function requestReply() {
  const c = ui.chat;
  c.thinking = true; c.error = null; render();
  const history = [{ role: 'user', content: '(Start the role-play now with your first line. Greet me and set the scene.)' },
    ...c.messages.map(m => ({ role: m.user ? 'user' : 'assistant', content: m.text }))];
  try {
    const turn = await AI.tutorReply(c.scenario, history, S.profile);
    if (turn.correction) { const lu = [...c.messages].reverse().find(m => m.user); if (lu) lu.correction = turn.correction; }
    c.messages.push({ user: false, text: turn.reply, translation: turn.translation, show: false });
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
  c.input = '';
  c.userCount++;
  requestReply();
}

function renderChat() {
  const c = ui.chat;
  const auto = localStorage.getItem('lp-autospeak') !== '0';
  return `<div class="chat"><div class="chat-head"><button class="icon-btn" data-act="closeChat">‹</button><b class="grow">${c.scenario.emoji} ${esc(c.scenario.title)}</b>
      <button class="icon-btn" data-act="toggleAutoSpeak">${auto ? '🔊' : '🔇'}</button></div>
    <div class="chat-body" id="chatBody">
      <div class="chat-intro"><div class="big">${c.scenario.emoji}</div><b>${esc(c.scenario.title)}</b><p class="muted xs">${T('Dokunarak çeviriyi gör · Hoparlörle dinle · Mikrofonla konuş', 'Tap for translation · Listen · Speak with the mic')}</p></div>
      ${c.messages.map((m, i) => `<div class="msg ${m.user ? 'me' : 'ai'}">
        <div class="bubble-row">${m.user ? '' : ''}<div class="bubble" data-act="toggleTr" data-i="${i}">${esc(m.text)}${m.show && m.translation ? `<hr><span class="tr">${esc(m.translation)}</span>` : ''}</div>
          ${m.user ? '' : `<button class="speak sm" data-act="speak" data-text="${esc(m.text)}">🔊</button>`}</div>
        ${m.correction ? `<div class="correction">✏️ ${esc(m.correction)}</div>` : ''}</div>`).join('')}
      ${c.thinking ? '<div class="msg ai"><div class="bubble typing"><i></i><i></i><i></i></div></div>' : ''}
      ${c.error ? `<div class="center"><p class="err xs">${esc(c.error)}</p><button class="link" data-act="retryChat">${T('Tekrar dene', 'Retry')}</button></div>` : ''}
    </div>
    <div class="chat-input">
      <button class="mic sm ${c.listening ? 'rec' : ''}" data-act="chatMic">${c.listening ? '⏹' : '🎤'}</button>
      <textarea rows="1" class="field" id="chatInput" data-input="chat" placeholder="${T(`${target().name()} yaz veya konuş…`, `Type or speak in ${target().name()}…`)}">${esc(c.input)}</textarea>
      <button class="send" data-act="sendChat" id="sendBtn" ${c.input.trim() && !c.thinking ? '' : 'disabled'}>➤</button></div></div>`;
}

// =====================================================================
// RENDER
// =====================================================================
function renderTabbar() {
  const tab = (r, icon, label) => `<button class="${ui.route === r ? 'on' : ''}" data-act="tab" data-v="${r}"><span>${icon}</span><small>${label}</small></button>`;
  return `<nav class="tabbar">${tab('home', '🏠', T('Öğren', 'Learn'))}${tab('practice', '💬', T('Pratik', 'Practice'))}${tab('stats', '📊', T('İlerleme', 'Progress'))}${tab('settings', '⚙️', T('Ayarlar', 'Settings'))}</nav>`;
}

function render() {
  setLang(S.profile?.appLanguage || ui.draft?.appLanguage || getLang());
  let html;
  if (!S.profile) html = renderOnboarding();
  else if (ui.lesson) html = renderLesson();
  else if (ui.chat) html = renderChat();
  else {
    const page = { home: renderHome, practice: renderPractice, stats: renderStats, settings: renderSettings }[ui.route] || renderHome;
    html = `<main class="page">${page()}</main>${renderTabbar()}`;
  }
  $app.innerHTML = html;
  if (document.getElementById('confetti')) confetti();
  const cb = document.getElementById('chatBody');
  if (cb) cb.scrollTop = cb.scrollHeight;
  const ans = $app.querySelector('textarea.answer:not([disabled])');
  if (ans && !('ontouchstart' in window)) ans.focus();
}

// =====================================================================
// OLAYLAR
// =====================================================================
const actions = {
  // --- onboarding
  obLang: el => { ui.draft.appLanguage = el.dataset.v; setLang(el.dataset.v); if (ui.draft.target && !D.APP_LANGS[el.dataset.v].targets.includes(ui.draft.target)) ui.draft.target = null; render(); },
  obSet: el => { ui.draft[el.dataset.k] = el.dataset.v; render(); },
  obSkill: el => { const s = ui.draft.skills; const i = s.indexOf(el.dataset.v); i >= 0 ? s.splice(i, 1) : s.push(el.dataset.v); render(); },
  obAllSkills: () => { ui.draft.skills = [...D.SKILL_ORDER]; render(); },
  obDaily: el => { ui.draft.dailyMinutes = Number(el.dataset.v); render(); },
  obBack: () => { ui.step = Math.max(0, ui.step - 1); render(); },
  obNext: () => {
    const step = STEPS[ui.step];
    if (step === 'preview') {
      S.profile = profileFromDraft(ui.draft);
      S.plan = ui.draft.plan;
      save();
      ui.draft = null; ui.step = 0; ui.route = 'home';
      render();
      loadMotivation();
      return;
    }
    if (step === 'ai') AI.keys.set(ui.aiForm.provider, ui.aiForm.key);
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
    try { await AI.testConnection(f); f.testOk = true; f.testMsg = T('Bağlantı başarılı! 🎉', 'Connected successfully! 🎉'); }
    catch (e) { f.testOk = false; f.testMsg = e.message; }
    f.testing = false; render();
  },
  aiSave: () => {
    const f = ui.aiForm;
    AI.keys.set(f.provider, f.key);
    S.profile.aiProvider = f.provider; S.profile.aiModel = f.model.trim() || AI.PROVIDERS[f.provider].model;
    save(); ui.editing = null; toast(T('✅ Yapay zekâ ayarları kaydedildi', '✅ AI settings saved')); render();
  },
  // --- gezinme
  tab: el => { ui.route = el.dataset.v; ui.editing = null; render(); window.scrollTo(0, 0); },
  startLesson: el => { const l = allLessons().find(x => x.id === el.dataset.id); if (l) openLesson(l); },
  lockedNode: () => { toast(T('🔒 Önce önceki dersleri tamamla', '🔒 Finish the previous lessons first')); navigator.vibrate?.(40); },
  extendPlan: async () => {
    ui.busy.extend = true; render();
    try { const units = await AI.generateNextUnits(S.plan, S.profile, P().recentMistakes); S.plan.units.push(...units); save(); }
    catch (e) { toast(e.message); }
    ui.busy.extend = false; render();
  },
  // --- ders
  retryLesson: () => loadLesson(),
  closeLesson: () => { stopListening(); ui.lesson = null; render(); },
  quitLesson: () => { if (confirm(T('Dersten çıkmak istiyor musun? İlerlemen kaydedilmeyecek.', "Quit the lesson? Your progress won't be saved."))) { stopListening(); window.speechSynthesis?.cancel(); ui.lesson = null; render(); } },
  beginLesson: () => { ui.lesson.started = Date.now(); ui.lesson.phase = 'ex'; render(); const ex = lessonEx(); if (ex.type === 'listening') setTimeout(() => speak(ex.prompt), 400); },
  check: () => { if (canCheck()) doCheck(); },
  nextEx: () => nextExercise(),
  choose: el => { const ex = lessonEx(); ui.lesson.response = { type: 'choice', value: ex.options[Number(el.dataset.i)] }; render(); },
  pick: el => { ui.lesson.picked.push(Number(el.dataset.i)); updateReorder(); },
  unpick: el => { ui.lesson.picked = ui.lesson.picked.filter(i => i !== Number(el.dataset.i)); updateReorder(); },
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
      () => { L.listening = false; if (ui.lesson === L) render(); })) { L.listening = true; render(); }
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
    if (P().gems >= 100 && P().streakFreezes < 3) { P().gems -= 100; P().streakFreezes++; save(); toast(T('🧊 Seri dondurucu alındı!', '🧊 Streak freeze purchased!')); render(); }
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
    const needsPlan = ['target', 'goal', 'level', 'goalDetails'].some(k => old[k] !== e[k]) || old.skills.join() !== e.skills.join();
    S.profile = e; save(); ui.editing = null; render();
    if (needsPlan) regenPlan(old.target !== e.target);
  },
  regenPlan: () => regenPlan(false),
  setAppLang: el => {
    const p = S.profile; p.appLanguage = el.dataset.v;
    let changed = false;
    if (p.target === el.dataset.v) { p.target = D.APP_LANGS[el.dataset.v].targets[0]; changed = true; }
    P().motivationDay = null;
    save(); render(); loadMotivation();
    if (changed) regenPlan(true);
  },
  exportData: () => {
    const blob = new Blob([JSON.stringify(S, null, 2)], { type: 'application/json' });
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = `linguapath-${dayKey()}.json`; a.click();
  },
  resetAll: () => {
    if (!confirm(T('Tüm ilerlemen, planın ve API anahtarların silinecek. Emin misin?', 'All progress, your plan and API keys will be deleted. Are you sure?'))) return;
    localStorage.removeItem(STORE); AI.keys.clearAll();
    S = load(); ui.route = 'home'; ui.editing = null; ui.aiForm = null; ui.draft = null; ui.step = 0; render();
  },
};

function updateReorder() {
  const L = ui.lesson, ex = lessonEx();
  L.response = L.picked.length ? { type: 'text', value: L.picked.map(i => ex.words[i]).join(' ') } : null;
  render();
}

async function regenPlan(replaceOnFailure) {
  ui.busy.regen = true; render();
  try { S.plan = await AI.generatePlan(S.profile); toast(T('✨ Yeni kişisel planın hazır!', '✨ Your new personal plan is ready!')); }
  catch (e) { if (replaceOnFailure || !S.plan) S.plan = D.fallbackPlan(S.profile); toast(e.message); }
  save(); ui.busy.regen = false; render();
}

async function loadMotivation() {
  const p = S.profile;
  if (!p || P().motivationDay === dayKey()) return;
  let text = null;
  if (AI.keys.get(p.aiProvider)) { try { text = await AI.motivation(p, currentStreak(), P().totalXP, P().lastGoalDay === dayOffset(-1)); } catch { /* yerel mesaj */ } }
  P().motivationText = text || D.dailyMotivation(p);
  P().motivationDay = dayKey();
  save();
  if (!ui.lesson && !ui.chat && ui.route === 'home') render();
}

document.addEventListener('click', e => {
  const el = e.target.closest('[data-act]');
  if (!el || el.disabled) return;
  const fn = actions[el.dataset.act];
  if (fn) { e.preventDefault(); fn(el, e); }
});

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
    if (next && STEPS[ui.step] === 'ai') next.textContent = ui.aiForm.key ? T('Planımı oluştur ✨', 'Create my plan ✨') : T('Şimdilik atla', 'Skip for now');
  } else if (k === 'answer') {
    ui.lesson.response = { type: 'text', value: el.value };
    const b = document.getElementById('checkBtn'); if (b) b.disabled = !canCheck();
    const wc = document.getElementById('wc'); if (wc) wc.textContent = `${wordCount(el.value)} ${T('kelime', 'words')}`;
  } else if (k === 'chat') {
    ui.chat.input = el.value;
    const b = document.getElementById('sendBtn'); if (b) b.disabled = !el.value.trim() || ui.chat.thinking;
  } else if (k.startsWith('ep:')) {
    ui.editProfile[k.slice(3)] = el.value;
  }
});

document.addEventListener('change', e => {
  const el = e.target;
  if (el.dataset?.input === 'importData' && el.files?.[0]) {
    el.files[0].text().then(t => {
      try { const j = JSON.parse(t); if (!j.profile) throw 0; localStorage.setItem(STORE, JSON.stringify(j)); S = load(); toast(T('✅ İlerleme içe aktarıldı', '✅ Progress imported')); render(); }
      catch { toast(T('Geçersiz dosya', 'Invalid file')); }
    });
  }
});

document.addEventListener('keydown', e => {
  if (e.key !== 'Enter' || e.shiftKey || e.isComposing) return;
  if (e.target.id === 'chatInput') { e.preventDefault(); sendChat(); return; }
  if (ui.lesson?.phase === 'ex') {
    if (e.target.tagName === 'TEXTAREA' && lessonEx().type === 'writing') return;
    e.preventDefault();
    if (ui.lesson.check && ui.lesson.check !== 'checking') nextExercise();
    else if (!ui.lesson.check && canCheck()) doCheck();
  }
});

document.addEventListener('visibilitychange', () => { if (!document.hidden && S.profile) { refreshStreak(); if (!ui.lesson && !ui.chat) render(); } });

// =====================================================================
// Başlat
// =====================================================================
if (S.profile) refreshStreak();
render();
loadMotivation();

if ('serviceWorker' in navigator && location.protocol === 'https:') {
  navigator.serviceWorker.register('./sw.js').catch(() => {});
}
