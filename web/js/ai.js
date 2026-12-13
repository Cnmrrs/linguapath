import { T } from './i18n.js';
import { APP_LANGS, TARGETS, GOALS, LEVELS, SKILL_ORDER, uid } from './data.js';

export const PROVIDERS = {
  claude: { name: 'Claude', company: 'Anthropic', model: 'claude-sonnet-5-5', models: ['claude-sonnet-5-5', 'claude-haiku-5-5', 'claude-opus-5-5'],
    placeholder: 'sk-ant-...', keyUrl: 'https://console.anthropic.com/settings/keys', icon: '✳️' },
  openai: { name: 'ChatGPT', company: 'OpenAI', model: 'gpt-5-mini', models: ['gpt-5-mini', 'gpt-5', 'gpt-4.1-mini'],
    placeholder: 'sk-...', keyUrl: 'https://platform.openai.com/api-keys', icon: '💬' },
  gemini: { name: 'Gemini', company: 'Google', model: 'gemini-2.5-flash', models: ['gemini-2.5-flash', 'gemini-2.5-pro', 'gemini-2.5-flash-lite'],
    placeholder: 'AIza...', keyUrl: 'https://aistudio.google.com/app/apikey', icon: '🪄' },
};

// ---------- API anahtarı (yalnızca bu tarayıcının localStorage'ında) ----------
export const keys = {
  get: p => localStorage.getItem('lp-key-' + p) || '',
  set: (p, v) => (v && v.trim() ? localStorage.setItem('lp-key-' + p, v.trim()) : localStorage.removeItem('lp-key-' + p)),
  clearAll: () => Object.keys(PROVIDERS).forEach(p => localStorage.removeItem('lp-key-' + p)),
};

export class AIError extends Error {
  constructor(status, msg) {
    let text;
    if (status === 0) text = T('Bağlantı kurulamadı. İnternetini ve API anahtarını kontrol et.', "Couldn't connect. Check your internet and API key.");
    else if (status === 401 || status === 403) text = T(`API anahtarı geçersiz veya yetkisiz (${status}).`, `API key is invalid or unauthorized (${status}).`);
    else if (status === 429) text = T('İstek limiti aşıldı ya da bakiye yetersiz (429). Biraz sonra tekrar dene.', 'Rate limit or quota exceeded (429). Try again shortly.');
    else if (status === -1) text = T('API anahtarı yok. Ayarlar > Yapay zekâ bölümünden ekle.', 'No API key. Add one in Settings > AI.');
    else if (status === -3) text = T('Yapay zekâ çok uzun sürdü, istek iptal edildi. Tekrar dene ya da Ayarlar\'da Hızlı modu aç.', 'The AI took too long and the request was cancelled. Retry, or turn on Fast mode in Settings.');
    else if (status === -2) text = T('Yapay zekâ yanıtı okunamadı. Tekrar dene.', "Couldn't read the AI response. Please retry.");
    else text = T(`Yapay zekâ hatası (${status}): ${msg}`, `AI error (${status}): ${msg}`);
    super(text);
    this.status = status;
  }
}

// Etkinlik sayacı: arayüzdeki ince yükleme çubuğu için
let pending = 0;
const listeners = new Set();
export const onActivity = fn => listeners.add(fn);
const bump = d => { pending = Math.max(0, pending + d); listeners.forEach(fn => fn(pending)); };

async function post(url, headers, body, timeout) {
  bump(1);
  try { return await postRaw(url, headers, body, timeout); } finally { bump(-1); }
}

async function postRaw(url, headers, body, timeout = 45000) {
  let res, text;
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), timeout);
  try {
    res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify(body), signal: ctl.signal });
    text = await res.text();
  } catch {
    throw new AIError(ctl.signal.aborted ? -3 : 0);
  } finally { clearTimeout(timer); }
  let json = null;
  try { json = JSON.parse(text); } catch { /* boş */ }
  if (!res.ok) throw new AIError(res.status, (json && (json.error?.message || json.message)) || text.slice(0, 200));
  return json || {};
}

const JSON_ONLY = '\n\nRespond ONLY with a single valid JSON object. No markdown fences, no commentary.';

/** cfg: {provider, model, key} */
// Hızlı mod: sohbet, değerlendirme ve hızlı antrenmanda sağlayıcının en hızlı modelini kullanır.
export const FAST_MODELS = { claude: 'claude-haiku-5-5', openai: 'gpt-5-mini', gemini: 'gemini-2.5-flash-lite' };
export const fastMode = () => localStorage.getItem('lp-fast') !== '0';
export const setFastMode = on => localStorage.setItem('lp-fast', on ? '1' : '0');

export async function complete(cfg, system, messages, json = false, maxTokens = 4000, timeout = 45000) {
  if (!cfg.key) throw new AIError(-1);
  const model = (cfg.model || '').trim() || PROVIDERS[cfg.provider].model;
  const sys = json ? system + JSON_ONLY : system;
  let text = '';
  if (cfg.provider === 'claude') {
    const j = await post('https://api.anthropic.com/v1/messages', {
      'x-api-key': cfg.key, 'anthropic-version': '2023-06-01', 'anthropic-dangerous-direct-browser-access': 'true',
    }, { model, max_tokens: maxTokens, system: sys, messages }, timeout);
    text = (j.content || []).filter(b => b.type === 'text').map(b => b.text).join('');
  } else if (cfg.provider === 'openai') {
    const body = { model, messages: [{ role: 'system', content: sys }, ...messages], max_completion_tokens: maxTokens };
    // gpt-5 ailesi akıl yürütme modelleri: hız için en düşük akıl yürütme
    if (/^(gpt-5|o\d)/.test(model)) body.reasoning_effort = /^gpt-5/.test(model) ? 'minimal' : 'low';
    if (json) body.response_format = { type: 'json_object' };
    const j = await post('https://api.openai.com/v1/chat/completions', { Authorization: `Bearer ${cfg.key}` }, body, timeout);
    text = j.choices?.[0]?.message?.content || '';
  } else {
    const generationConfig = { maxOutputTokens: maxTokens };
    // Gemini 2.5: düşünmeyi kapat (Pro'da kapatılamaz, en düşük bütçe)
    if (/gemini-2\.5/.test(model)) generationConfig.thinkingConfig = { thinkingBudget: /pro/.test(model) ? 128 : 0 };
    if (json) generationConfig.responseMimeType = 'application/json';
    const j = await post(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(cfg.key)}`, {}, {
      systemInstruction: { parts: [{ text: sys }] },
      contents: messages.map(m => ({ role: m.role === 'user' ? 'user' : 'model', parts: [{ text: m.content }] })),
      generationConfig,
    }, timeout);
    text = (j.candidates?.[0]?.content?.parts || []).map(p => p.text || '').join('');
  }
  if (!text) throw new AIError(-2);
  return text;
}

export function extractJSON(text) {
  let s = text.trim();
  const a = s.search(/[{[]/);
  const b = Math.max(s.lastIndexOf('}'), s.lastIndexOf(']'));
  if (a >= 0 && b > a) s = s.slice(a, b + 1);
  try { return JSON.parse(s); } catch { throw new AIError(-2); }
}

// ---------- Profil bağlamı ----------
function ctx(p) {
  const ui = APP_LANGS[p.appLanguage].english;
  const lines = [
    'LEARNER PROFILE',
    `- Native/interface language: ${ui}. Write ALL instructions, titles, explanations, meanings and feedback in ${ui}.`,
    `- Target language being learned: ${TARGETS[p.target].english} (${TARGETS[p.target].native}).`,
    `- Current level: ${LEVELS[p.level].cefr} (CEFR) — ${LEVELS[p.level].en}.`,
    `- Main reason for learning: ${GOALS[p.goal].prompt}`,
    `- Skills they want to focus on: ${p.skills.join(', ')}.`,
    `- Daily study time: ${p.dailyMinutes} minutes.`,
  ];
  if (TARGETS[p.target].script && p.translit !== 'off') lines.push(`- The learner is still learning the ${TARGETS[p.target].script} alphabet. They may type ${TARGETS[p.target].english} in Latin transliteration (e.g. "privet" for "привет"); treat correctly transliterated answers exactly like answers in the native script. The app shows transliteration itself, so write ${TARGETS[p.target].english} content in its normal script.`);
  if (p.goalDetails?.trim()) lines.push(`- Their goal in their own words: "${p.goalDetails.trim()}"`);
  if (p.name) lines.push(`- Name: ${p.name}`);
  return lines.join('\n');
}

const cfgOf = p => ({ provider: p.aiProvider, model: p.aiModel, key: keys.get(p.aiProvider) });
const fastCfg = p => (fastMode() ? { ...cfgOf(p), model: FAST_MODELS[p.aiProvider] } : cfgOf(p));

function toLesson(l, p) {
  const skill = SKILL_ORDER.includes(String(l.skill || '').toLowerCase().trim()) ? String(l.skill).toLowerCase().trim() : (p.skills[0] || 'grammar');
  return { id: uid(), title: String(l.title || ''), skill, topic: l.topic || l.title || '', objectives: Array.isArray(l.objectives) ? l.objectives : [],
    estimatedMinutes: Math.min(30, Math.max(5, Number(l.estimatedMinutes) || p.dailyMinutes)), completed: false, bestScore: null };
}
const toUnit = (u, p) => ({ id: uid(), title: String(u.title || ''), description: u.description || '', lessons: (u.lessons || []).map(l => toLesson(l, p)) });

export async function testConnection(cfg) {
  return complete(cfg, 'You are a helpful assistant.', [{ role: 'user', content: 'Reply with exactly the word: OK' }], false, 1000);
}

// ---------- Plan ----------
export async function generatePlan(p) {
  const ui = APP_LANGS[p.appLanguage].english;
  const system = 'You are a world-class language curriculum designer and an encouraging personal coach. You design highly personalized, goal-driven study plans. You always answer with strict JSON.';
  const user = `${ctx(p)}

TASK: Build a personalized study plan: 2 units × 5 lessons (10 lessons), from easiest to hardest, matched to the learner's level. (More units are added later as they progress.)
RULES:
- Every lesson must directly serve the learner's reason for learning, using realistic situations they will actually face.
- Each lesson has exactly one "skill" chosen ONLY from: ${p.skills.join(', ')}. Distribute lessons across these skills and vary them so consecutive lessons differ when possible.
- "estimatedMinutes" close to ${p.dailyMinutes} (between 5 and 30).
- "title", "description", "summary", "objectives", "weeklyFocus" in ${ui}. Short ${TARGETS[p.target].english} phrases may appear in titles.
- "topic": a precise English description of the lesson content (vocabulary themes, grammar points, situations) for a lesson generator.
- "summary": 2-3 warm, motivating sentences explaining why this plan fits their goal.
- "weeklyFocus": 3-4 concrete things they will be able to do after the first weeks.
- Teach progressively: lesson 1 assumes ONLY what the level says. A0 means the learner knows nothing — start with greetings, sounds and the most basic words, and introduce only a few new things per lesson.${TARGETS[p.target].script && p.level === 'beginner' ? `
- The target language uses the ${TARGETS[p.target].script} alphabet and the learner cannot read it yet: unit 1 MUST teach the alphabet step by step (5 "reading" lessons, a few letters each, with simple words made only from letters already taught). Its "topic" must list the exact letters.` : ''}

JSON schema:
{"title": string, "summary": string, "weeklyFocus": [string],
 "units": [{"title": string, "description": string,
   "lessons": [{"title": string, "skill": "speaking" | "writing" | "reading" | "grammar", "topic": string, "objectives": [string], "estimatedMinutes": number}]}]}`;
  const j = extractJSON(await complete(cfgOf(p), system, [{ role: 'user', content: user }], true, 4000, 90000));
  const units = (j.units || []).map(u => toUnit(u, p)).filter(u => u.lessons.length);
  if (!units.length) throw new AIError(-2);
  return { title: j.title || '', summary: j.summary || '', weeklyFocus: j.weeklyFocus || [], units, createdAt: Date.now() };
}

export async function generateNextUnits(plan, p, mistakes) {
  const done = plan.units.flatMap(u => u.lessons).map(l => `${l.title} [${l.skill}] score:${l.bestScore || 0}`);
  const user = `${ctx(p)}

Lessons already completed (title [skill] score%):
${done.slice(-25).join('\n')}

Recent mistakes to address:
${mistakes.slice(0, 15).join('\n')}

TASK: Create the NEXT 2 units × 5 lessons. Build on what was learned, slightly increase difficulty, recycle weak points, keep everything tied to the learner's goal. Skills only from: ${p.skills.join(', ')}. Texts in ${APP_LANGS[p.appLanguage].english}, "topic" in English.
JSON schema: {"units": [{"title": string, "description": string, "lessons": [{"title": string, "skill": string, "topic": string, "objectives": [string], "estimatedMinutes": number}]}]}`;
  const j = extractJSON(await complete(cfgOf(p), 'You are a language curriculum designer continuing a learner\'s personalized plan. Answer with strict JSON.',
    [{ role: 'user', content: user }], true, 6000, 90000));
  return (j.units || []).map(u => toUnit(u, p)).filter(u => u.lessons.length);
}

// ---------- Ders ----------
const MIX = {
  speaking: 'Mostly "speaking" (3-4 items) and "listening" (2-3 items), plus 1-2 "multipleChoice" about useful phrases for the situation. Add one short "grammarTip" only if a key structure is needed.',
  writing: '1 "grammarTip", several "translate" (mostly interface language → target language) and "reorder", 1-2 "fillBlank", and END with exactly 1 "writing" task.',
  reading: '1-2 "reading" items (each with 3 questions), plus "multipleChoice" vocabulary from the passage, 1-2 "translate" (target language → interface language) and 1 "fillBlank".',
  grammar: 'Start with 1 clear "grammarTip", then "fillBlank", "multipleChoice", "reorder" and "translate" items practising exactly that structure; end with 1 "listening".',
};

const TYPES = ['learn', 'grammarTip', 'multipleChoice', 'translate', 'fillBlank', 'reorder', 'reading', 'listening', 'speaking', 'writing'];
function normType(t) {
  const k = String(t || '').toLowerCase().replace(/[^a-z]/g, '');
  return TYPES.find(x => x.toLowerCase() === k) || null;
}
function validEx(e) {
  switch (e.type) {
    case 'learn': return !!e.word && !!e.meaning;
    case 'grammarTip': return !!e.prompt;
    case 'multipleChoice': return Array.isArray(e.options) && e.options.length >= 2 && e.answer != null;
    case 'fillBlank': case 'translate': case 'listening': case 'speaking': return e.answer != null && !!e.prompt;
    case 'reorder': return e.answer != null && Array.isArray(e.words) && e.words.length > 0;
    case 'reading': return !!e.passage && Array.isArray(e.questions) && e.questions.length > 0;
    case 'writing': return !!e.prompt;
    default: return false;
  }
}

export async function generateLesson(spec, p, mistakes) {
  const ui = APP_LANGS[p.appLanguage].english;
  const tl = TARGETS[p.target].english;
  const beginner = ['beginner', 'a1'].includes(p.level);
  // Hızlı antrenman / tekrar kısa tutulur: daha az içerik = çok daha hızlı yanıt
  const count = spec.isAdHoc ? (beginner ? 7 : 6) : Math.min(12, Math.max(7, Math.round(spec.estimatedMinutes * (beginner ? 1 : 0.7))));
  const alphabet = TARGETS[p.target].script && /alphabet|letter/i.test(`${spec.topic} ${spec.title}`);
  const review = !mistakes.length || spec.isAdHoc ? '' : '\nAlso weave in 1-2 items that recycle these recent mistakes:\n' + mistakes.slice(0, 6).join('\n');
  const system = `You are an expert ${tl} teacher who creates engaging, accurate, level-appropriate interactive lessons for a language-learning app. Content must be natural, correct ${tl}. You always answer with strict JSON.`;
  const user = `${ctx(p)}

LESSON
- Title: ${spec.title}
- Skill focus: ${spec.skill}
- Topic: ${spec.topic}
- Objectives: ${(spec.objectives || []).join('; ')}
- Length: about ${spec.estimatedMinutes} minutes → exactly ${count} exercises.
- Exercise mix: ${MIX[spec.skill]}${review}

PEDAGOGY — THE MOST IMPORTANT RULE: this is a lesson that TEACHES, not a test. Teach first, then practise.
- Every new word, phrase or letter must be introduced in a "learn" item (and every new structure in a "grammarTip") BEFORE any exercise asks about it. Never test something that was not taught in this lesson${beginner ? '' : ' or that a learner at this level would not already know'}.
- Work in small cycles: teach 2-3 items → recognise them (multipleChoice: ${tl} → meaning in ${ui}) → recall (meaning → ${tl}, fillBlank) → produce (reorder, translate, speaking). Practice sentences use only words taught so far${beginner ? ' (plus the very simplest function words, which must also be taught first)' : ''}.
- ${beginner ? 'At least 40% of the items are "learn"/"grammarTip". Keep sentences very short (2-5 words). The first item is always a "learn" item.' : 'Introduce new vocabulary with 3-5 "learn" items before using it.'}
- Every "explanation" briefly says WHY the answer is right, so the learner learns from mistakes.${alphabet ? `
- ALPHABET LESSON: "learn" items teach single letters. "word" = the letter in upper and lower case (e.g. "Д д"), "meaning" = how it sounds explained for a ${ui} speaker, "example" = a short word using only letters taught so far, "exampleMeaning" its meaning. Exercises: recognise the letter's sound, read short words (multipleChoice with the word's meaning), listening (type the short word you hear).` : ''}

LANGUAGE RULES: "instruction", "explanation", "intro", "meaning" and grammar explanations in ${ui}. Practice content in ${tl}. Difficulty strictly at ${LEVELS[p.level].cefr}. Make the situations relevant to the learner's goal.

Return JSON:
{
  "intro": "1-2 motivating sentences in ${ui} linking this lesson to the learner's goal",
  "vocabulary": [{"word": "${tl} word/phrase", "meaning": "${ui} meaning", "example": "short ${tl} example"}],
  "exercises": [ ...exactly ${count} objects... ]
}
"vocabulary" has 3-5 items. Keep every text short: this must load fast.

Exercise object types (field "type"):
- "learn": {"type","word": the new ${tl} word/phrase,"meaning": ${ui} meaning,"example": short ${tl} example sentence using it,"exampleMeaning": ${ui} translation of the example,"note": optional 1-sentence pronunciation or usage tip in ${ui}}
- "grammarTip": {"type","instruction": short title,"prompt": clear explanation in ${ui} with 2-3 ${tl} examples, use \\n for new lines}
- "multipleChoice": {"type","instruction","prompt","options":[4 strings],"answer": exactly one of the options,"explanation"}
- "translate": {"type","instruction","prompt": sentence to translate,"answer": best translation,"acceptableAnswers":[other correct translations],"explanation"}
- "fillBlank": {"type","instruction","prompt": ${tl} sentence with ___ for the gap,"options":[3-4 choices],"answer": the correct choice,"explanation"}
- "reorder": {"type","instruction","prompt": ${ui} meaning of the sentence,"answer": correct ${tl} sentence,"words": the answer's words shuffled (exactly the tokens of the answer without punctuation, plus 1-2 distractor words),"explanation"}
- "reading": {"type","instruction","prompt": "","passage": ${tl} text for the level (60-180 words) related to the goal,"questions":[{"question","options":[4],"answer": one of the options}] (3 questions; questions in ${ui} for A0-A2, in ${tl} for B1+)}
- "listening": {"type","instruction","prompt": ${tl} sentence that the app will read aloud (learner types what they hear),"answer": the same sentence,"explanation": its meaning in ${ui}}
- "speaking": {"type","instruction","prompt": a ${tl} sentence to say aloud, or (B1+) a short question to answer orally,"answer": the sentence itself or a sample answer,"explanation": meaning / pronunciation tip in ${ui}}
- "writing": {"type","instruction","prompt": writing task in ${ui} (level-appropriate, 2-6 sentences, goal-related),"answer": a model answer in ${tl}}`;
  const j = extractJSON(await complete(spec.isAdHoc ? fastCfg(p) : cfgOf(p), system, [{ role: 'user', content: user }], true, spec.isAdHoc ? 3000 : 5000, 60000));
  const exercises = (j.exercises || []).map(e => ({ ...e, id: uid(), type: normType(e.type), instruction: e.instruction || '', prompt: e.prompt || '' }))
    .filter(e => e.type && validEx(e));
  if (!exercises.length) throw new AIError(-2);
  const vocabulary = Array.isArray(j.vocabulary) ? j.vocabulary.filter(v => v && v.word) : [];
  // Model "learn" kartı üretmediyse kelimeleri alıştırmalardan önce öğret
  if (!exercises.some(e => e.type === 'learn') && vocabulary.length) {
    exercises.unshift(...vocabulary.map(v => ({ id: uid(), type: 'learn', instruction: '', prompt: '', word: v.word, meaning: v.meaning || '', example: v.example || '', exampleMeaning: '' })));
  }
  return { intro: j.intro || '', vocabulary, exercises };
}

// ---------- Değerlendirme ----------
export async function evaluate(mode, task, reference, answer, p) {
  const ui = APP_LANGS[p.appLanguage].english;
  const tl = TARGETS[p.target].english;
  const cefr = LEVELS[p.level].cefr;
  const rubric = {
    translation: `The learner translated or answered a prompt. Mark correct=true if the meaning is right and the grammar is acceptable for level ${cefr}. Ignore capitalization, punctuation and missing accent marks. Synonyms and different word order are fine if natural.`,
    listening: `The learner typed a ${tl} sentence they heard. Mark correct=true if it matches the sentence apart from capitalization, punctuation, accents and at most one small typo.`,
    speaking: `This is a speech-to-text transcript (or typed text) of the learner's ${tl} answer (it may contain recognition errors). If the task was to read a sentence aloud, mark correct=true if the transcript is close to it. If the task was a question, mark correct=true if the answer is understandable, relevant and reasonably correct for level ${cefr}.`,
    writing: `Evaluate the learner's ${tl} writing for the task at level ${cefr}. score 0-100 (task completion, grammar, vocabulary). correct=true if score >= 60. In 'corrected' give the fully corrected version of THEIR text. In 'feedback' give 2-4 short, encouraging, concrete tips.`,
  }[mode];
  const latin = TARGETS[p.target].script && p.translit !== 'off'
    ? `\nThe learner may write ${tl} in Latin transliteration instead of the ${TARGETS[p.target].script} alphabet. Accept it fully: never mark an answer wrong only because of the script.` : '';
  const user = `Learner level: ${cefr}. Interface language: ${ui}.
${rubric}${latin}

Task: ${task}
Reference / expected answer: ${reference || '-'}
Learner's answer: ${answer}

Return JSON: {"correct": boolean, "score": integer 0-100, "feedback": "short encouraging explanation in ${ui}", "corrected": "corrected ${tl} version or null"}`;
  const j = extractJSON(await complete(fastCfg(p), `You are a kind but precise ${tl} teacher grading answers in a language-learning app. Answer with strict JSON.`,
    [{ role: 'user', content: user }], true, 700, 30000));
  return { correct: !!j.correct, score: j.score != null ? Math.round(Number(j.score)) : null, feedback: j.feedback || null, corrected: j.corrected || null };
}

// ---------- Sohbet partneri ----------
export async function tutorReply(scenario, history, p) {
  const ui = APP_LANGS[p.appLanguage].english;
  const tl = TARGETS[p.target].english;
  const system = `You are a friendly native ${tl} speaker acting as a conversation partner and tutor in a language-learning app.
ROLE-PLAY: ${scenario.setup}
${ctx(p)}

RULES:
- Speak ONLY ${tl} in "reply". Match level ${LEVELS[p.level].cefr}: simple words and short sentences for beginners, richer language for advanced learners.
- Keep replies short (1-3 sentences) and always end with a question or prompt that keeps the conversation going.
- Stay in character, be warm and encouraging.
- "translation": ${ui} translation of your reply.
- "correction": if the learner's LAST message contains mistakes, a brief, kind ${ui} note showing the corrected sentence; otherwise null.
Respond ONLY with JSON: {"reply": string, "translation": string, "correction": string or null}`;
  const j = extractJSON(await complete(fastCfg(p), system, history, true, 500, 30000));
  if (!j.reply) throw new AIError(-2);
  return j;
}

// ---------- Motivasyon ----------
export async function motivation(p, streak, totalXP, metYesterday) {
  const user = `${ctx(p)}
Current streak: ${streak} days. Total XP: ${totalXP}. Did they hit the goal yesterday: ${metYesterday ? 'yes' : 'no'}.
Write ONE motivational message (max 2 short sentences, 1-2 emojis) in ${APP_LANGS[p.appLanguage].english} that connects today's practice to their personal goal. You may include one tiny ${TARGETS[p.target].english} phrase. Plain text only.`;
  const t = await complete(fastCfg(p), 'You are an upbeat, witty personal language coach. You write very short, personal motivational messages.',
    [{ role: 'user', content: user }], false, 300);
  return t.trim().replace(/^"|"$/g, '');
}
