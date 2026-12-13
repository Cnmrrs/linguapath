import { T } from './i18n.js';

// ---------- Diller ----------
export const APP_LANGS = {
  tr: { flag: '🇹🇷', native: 'Türkçe', english: 'Turkish', targets: ['en', 'fr', 'it', 'es', 'ru'] },
  en: { flag: '🇬🇧', native: 'English', english: 'English', targets: ['tr', 'fr', 'it', 'es', 'ru'] },
};

export const TARGETS = {
  en: { flag: '🇬🇧', name: () => T('İngilizce', 'English'), english: 'English', native: 'English', speech: 'en-US', hello: 'Hello!' },
  tr: { flag: '🇹🇷', name: () => T('Türkçe', 'Turkish'), english: 'Turkish', native: 'Türkçe', speech: 'tr-TR', hello: 'Merhaba!' },
  fr: { flag: '🇫🇷', name: () => T('Fransızca', 'French'), english: 'French', native: 'Français', speech: 'fr-FR', hello: 'Bonjour !' },
  it: { flag: '🇮🇹', name: () => T('İtalyanca', 'Italian'), english: 'Italian', native: 'Italiano', speech: 'it-IT', hello: 'Ciao!' },
  es: { flag: '🇪🇸', name: () => T('İspanyolca', 'Spanish'), english: 'Spanish', native: 'Español', speech: 'es-ES', hello: '¡Hola!' },
  ru: { flag: '🇷🇺', name: () => T('Rusça', 'Russian'), english: 'Russian', native: 'Русский', speech: 'ru-RU', hello: 'Привет!', script: 'cyrillic' },
};

// ---------- Latin harfleriyle yazım (Kiril → Latin) ----------
// Okuma-yazma gelişene kadar Rusça kelimeler Latin harfleriyle de gösterilir ve Latin harfleriyle yazılan cevaplar kabul edilir.
const CYR = { а: 'a', б: 'b', в: 'v', г: 'g', д: 'd', е: 'e', ё: 'yo', ж: 'zh', з: 'z', и: 'i', й: 'y', к: 'k', л: 'l', м: 'm', н: 'n', о: 'o', п: 'p',
  р: 'r', с: 's', т: 't', у: 'u', ф: 'f', х: 'kh', ц: 'ts', ч: 'ch', ш: 'sh', щ: 'shch', ъ: '', ы: 'y', ь: "'", э: 'e', ю: 'yu', я: 'ya' };
export const hasCyrillic = s => /[\u0400-\u04FF]/.test(String(s || ''));
export function translit(s) {
  return String(s ?? '').replace(/[\u0400-\u04FF]/g, ch => {
    const lo = ch.toLowerCase();
    const r = CYR[lo];
    if (r == null) return ch;
    return ch !== lo && r ? r[0].toUpperCase() + r.slice(1) : r;
  });
}
export const usesScript = code => !!TARGETS[code]?.script;

// ---------- Amaçlar ----------
export const GOALS = {
  travel: { icon: '✈️', title: () => T('Seyahat', 'Travel'), sub: () => T('Gezerken rahatça iletişim kur', 'Get around with confidence'),
    prompt: 'Travel: getting around, hotels, restaurants, transport, asking for help, small talk with locals.',
    topics: ['Greetings and introductions', 'At the airport and hotel', 'Ordering food and drinks', 'Asking for directions and transport', 'Shopping and bargaining', 'Emergencies and help'] },
  career: { icon: '💼', title: () => T('İş & Kariyer', 'Work & Career'), sub: () => T('Toplantı, e-posta, mülakat', 'Meetings, emails, interviews'),
    prompt: 'Work & career: meetings, emails, presentations, job interviews, professional small talk.',
    topics: ['Introducing yourself professionally', 'Writing work emails', 'Meetings and opinions', 'Phone and video calls', 'Job interview', 'Presenting results'] },
  exam: { icon: '🎓', title: () => T('Sınava hazırlık', 'Exam prep'), sub: () => T('IELTS, TOEFL, DELF, DELE, YDS…', 'IELTS, TOEFL, DELF, DELE…'),
    prompt: 'Passing a standardized language exam (e.g. IELTS/TOEFL/DELF/DELE/TORFL): exam task types, accuracy, academic vocabulary.',
    topics: ['Exam format and core grammar', 'Reading strategies', 'Essay structure', 'Speaking task practice', 'Academic vocabulary', 'Listening for detail'] },
  relocation: { icon: '🏠', title: () => T('Yurt dışına taşınma', 'Moving abroad'), sub: () => T('Günlük yaşam, resmi işler, komşular', 'Daily life, paperwork, neighbours'),
    prompt: 'Moving to a country where the language is spoken: daily life, bureaucracy, renting, doctors, neighbours, shopping.',
    topics: ['Settling in and introductions', 'Renting a flat', 'At the doctor', 'Bank and paperwork', 'Supermarket and services', 'Talking with neighbours'] },
  education: { icon: '📚', title: () => T('Okul / Üniversite', 'School / University'), sub: () => T('Derslerde ve akademik metinlerde başarı', 'Succeed in classes and academic texts'),
    prompt: 'Studying at school/university in the language: lectures, academic reading and writing, discussions.',
    topics: ['Classroom language', 'Understanding lectures', 'Academic reading', 'Writing summaries', 'Group discussions', 'Presentations'] },
  relationships: { icon: '❤️', title: () => T('Aile, partner, arkadaşlar', 'Family, partner, friends'), sub: () => T('Sevdiklerinle onların dilinde konuş', 'Talk to loved ones in their language'),
    prompt: 'Communicating with a partner, family or friends: emotions, daily conversation, family events, informal speech.',
    topics: ['Talking about yourself and family', 'Feelings and emotions', 'Daily routines together', 'Making plans', 'Family celebrations', 'Resolving misunderstandings'] },
  culture: { icon: '🎬', title: () => T('Film, müzik, kitap', 'Movies, music, books'), sub: () => T('Altyazısız izle, orijinalinden oku', 'Watch without subtitles, read originals'),
    prompt: 'Enjoying culture: films, series, music, books, internet content; understanding natural, informal language.',
    topics: ['Talking about films and series', 'Music and lyrics', 'Books and stories', 'Slang and informal speech', 'Social media language', 'Reviews and opinions'] },
  personal: { icon: '🧠', title: () => T('Kişisel gelişim', 'Personal growth'), sub: () => T('Beyin egzersizi ve yeni bir beceri', 'Brain training and a new skill'),
    prompt: 'Personal growth and brain training: broad everyday language, steady progress, fun topics.',
    topics: ['Everyday basics', 'Hobbies and free time', 'Food and cooking', 'Weather and seasons', 'Stories in the past', 'Plans and dreams'] },
};

// ---------- Beceriler ----------
export const SKILLS = {
  speaking: { icon: '🎤', color: '#c4472b', title: () => T('Konuşma', 'Speaking'), sub: () => T('Telaffuz, dinleme ve sohbet', 'Pronunciation, listening, conversation') },
  writing: { icon: '✍️', color: '#2f6fdb', title: () => T('Yazma', 'Writing'), sub: () => T('Cümle kurma, mesaj ve metin yazma', 'Building sentences, messages, texts') },
  reading: { icon: '📖', color: '#17784f', title: () => T('Okuma', 'Reading'), sub: () => T('Metinleri anlama, kelime hazinesi', 'Understanding texts, vocabulary') },
  grammar: { icon: '📐', color: '#7a4fd6', title: () => T('Gramer', 'Grammar'), sub: () => T('Kurallar ve doğru yapı', 'Rules and correct structure') },
};
export const SKILL_ORDER = ['speaking', 'writing', 'reading', 'grammar'];

// ---------- Seviyeler ----------
export const LEVELS = {
  beginner: { cefr: 'A0', title: () => T('Sıfırdan başlıyorum', 'Complete beginner'), en: 'absolute beginner, knows nothing yet' },
  a1: { cefr: 'A1', title: () => T('Birkaç kelime biliyorum', 'I know a few words'), en: 'knows some words and very basic phrases' },
  a2: { cefr: 'A2', title: () => T('Basit cümleler kurabiliyorum', 'I can make simple sentences'), en: 'can form simple sentences about familiar topics' },
  b1: { cefr: 'B1', title: () => T('Günlük konuları konuşabiliyorum', 'I can talk about everyday topics'), en: 'can handle everyday conversations' },
  b2: { cefr: 'B2', title: () => T('Rahatça iletişim kuruyorum', 'I communicate comfortably'), en: 'communicates fluently on most topics' },
  c1: { cefr: 'C1', title: () => T('İleri seviyeyim, cilalamak istiyorum', 'Advanced, want to polish'), en: 'advanced, wants nuance and precision' },
};

export const DAILY_OPTIONS = [
  { min: 5, emoji: '🌱', tr: 'Rahat', en: 'Casual' },
  { min: 10, emoji: '🙂', tr: 'Normal', en: 'Regular' },
  { min: 15, emoji: '💪', tr: 'Ciddi', en: 'Serious' },
  { min: 20, emoji: '🔥', tr: 'Yoğun', en: 'Intense' },
  { min: 30, emoji: '🚀', tr: 'Çılgın', en: 'Insane' },
];

// ---------- Sohbet senaryoları ----------
export const freeScenario = () => ({ id: 'free', emoji: '💬', title: T('Serbest sohbet', 'Free conversation'),
  setup: 'Free, friendly conversation. Ask the learner about their life, interests and their reason for learning, and keep it engaging.' });

export function scenarios(goal) {
  const s = (id, emoji, tr, en, setup) => ({ id, emoji, title: T(tr, en), setup });
  switch (goal) {
    case 'travel': return [
      s('hotel', '🏨', 'Otelde check-in', 'Hotel check-in', 'You are a hotel receptionist. The learner is checking in.'),
      s('cafe', '☕️', 'Kafede sipariş', 'Ordering at a café', "You are a waiter in a café. Take the learner's order and chat a bit."),
      s('directions', '🗺️', 'Yol tarifi sorma', 'Asking for directions', 'You are a local on the street. The learner is lost and asks for directions.'),
      s('market', '🛍️', 'Pazarda alışveriş', 'Shopping at a market', 'You are a market vendor. The learner wants to buy things and maybe bargain.')];
    case 'career': return [
      s('interview', '💼', 'İş mülakatı', 'Job interview', 'You are an interviewer conducting a job interview for a role the learner wants.'),
      s('meeting', '📊', 'Ekip toplantısı', 'Team meeting', 'You are a colleague in a team meeting discussing a project status.'),
      s('smalltalk', '🤝', 'Ofiste sohbet', 'Office small talk', 'You are a friendly coworker making small talk at the coffee machine.'),
      s('client', '📞', 'Müşteri görüşmesi', 'Client call', 'You are a client on a phone call discussing requirements and a deadline.')];
    case 'exam': return [
      s('speakingtest', '🎓', 'Sözlü sınav provası', 'Speaking test mock', 'You are an official language examiner running a speaking test. Ask one question at a time.'),
      s('opinion', '🧠', 'Fikir savunma', 'Defending an opinion', 'You are an examiner asking the learner to give and justify opinions on social topics.'),
      s('describe', '🖼️', 'Betimleme', 'Describing', 'You ask the learner to describe places, people, experiences in detail, as in a speaking exam.')];
    case 'relocation': return [
      s('flat', '🏠', 'Ev kiralama', 'Renting a flat', 'You are a landlord showing a flat to the learner.'),
      s('doctor', '🩺', 'Doktorda', 'At the doctor', 'You are a doctor; the learner describes symptoms.'),
      s('neighbour', '👋', 'Yeni komşu', 'New neighbour', 'You are a friendly neighbour meeting the learner who just moved in.'),
      s('office', '🏛️', 'Resmi daire', 'Government office', 'You are a clerk at a registration office helping with paperwork.')];
    case 'education': return [
      s('professor', '👩‍🏫', 'Hocayla görüşme', 'Talking to a professor', 'You are a university professor during office hours.'),
      s('classmate', '🎒', 'Sınıf arkadaşı', 'Classmate', 'You are a classmate planning a group project with the learner.'),
      s('seminar', '📚', 'Seminer tartışması', 'Seminar discussion', 'You lead a seminar discussion and ask the learner for their views on a reading.')];
    case 'relationships': return [
      s('family', '👨‍👩‍👧', 'Aile yemeği', 'Family dinner', "You are a member of the learner's partner's family at a dinner, curious and warm."),
      s('partner', '❤️', 'Partnerle sohbet', 'Chat with partner', "You are the learner's partner chatting about the day and making weekend plans."),
      s('friend', '🎉', 'Arkadaş buluşması', 'Meeting friends', 'You are a new friend at a party, casual and informal.')];
    case 'culture': return [
      s('movie', '🎬', 'Film sohbeti', 'Talking movies', 'You are a film fan discussing favourite films and series with the learner.'),
      s('music', '🎵', 'Müzik', 'Music', 'You are a music lover talking about artists, songs and concerts.'),
      s('book', '📖', 'Kitap kulübü', 'Book club', 'You run a book club and ask the learner about books they like.')];
    default: return [
      s('hobbies', '🎨', 'Hobiler', 'Hobbies', 'You chat about hobbies and free time.'),
      s('food', '🍝', 'Yemek & tarifler', 'Food & recipes', 'You are a chef friend talking about food and recipes.'),
      s('dreams', '🌟', 'Hayaller & planlar', 'Dreams & plans', "You talk about the learner's dreams, plans and goals.")];
  }
}

// ---------- Rozetler ----------
export const ACHIEVEMENTS = [
  { id: 'firstLesson', icon: '🏁', t: () => T('İlk adım', 'First step'), d: () => T('İlk dersini tamamla', 'Complete your first lesson'), ok: p => p.lessonsCompleted >= 1 },
  { id: 'streak3', icon: '🔥', t: () => T('Kıvılcım', 'Spark'), d: () => T('3 günlük seri', '3-day streak'), ok: p => p.bestStreak >= 3 },
  { id: 'streak7', icon: '🔥', t: () => T('Bir hafta!', 'One week!'), d: () => T('7 günlük seri', '7-day streak'), ok: p => p.bestStreak >= 7 },
  { id: 'streak30', icon: '☄️', t: () => T('Alev alev', 'On fire'), d: () => T('30 günlük seri', '30-day streak'), ok: p => p.bestStreak >= 30 },
  { id: 'streak100', icon: '👑', t: () => T('Efsane', 'Legend'), d: () => T('100 günlük seri', '100-day streak'), ok: p => p.bestStreak >= 100 },
  { id: 'xp500', icon: '⚡️', t: () => T('Enerjik', 'Energized'), d: () => T('500 XP topla', 'Earn 500 XP'), ok: p => p.totalXP >= 500 },
  { id: 'xp2000', icon: '🌩️', t: () => T('XP avcısı', 'XP hunter'), d: () => T('2000 XP topla', 'Earn 2000 XP'), ok: p => p.totalXP >= 2000 },
  { id: 'perfect', icon: '⭐️', t: () => T('Kusursuz', 'Flawless'), d: () => T('Hatasız bir ders', 'A lesson with no mistakes'), ok: p => p.perfectLessons >= 1 },
  { id: 'perfect10', icon: '✨', t: () => T('Mükemmeliyetçi', 'Perfectionist'), d: () => T('10 hatasız ders', '10 flawless lessons'), ok: p => p.perfectLessons >= 10 },
  { id: 'tutor20', icon: '💬', t: () => T('Sohbet ustası', 'Chatterbox'), d: () => T('Sohbet partnerine 20 mesaj', '20 messages to your tutor'), ok: p => p.tutorMessages >= 20 },
  { id: 'writer5', icon: '🖋️', t: () => T('Kalem ustası', 'Wordsmith'), d: () => T('5 yazma görevi', '5 writing tasks'), ok: p => p.writingsDone >= 5 },
  { id: 'speaker20', icon: '🎙️', t: () => T('Bülbül', 'Nightingale'), d: () => T('20 konuşma alıştırması', '20 speaking exercises'), ok: p => p.speakingDone >= 20 },
  { id: 'lessons25', icon: '🏆', t: () => T('Azimli', 'Determined'), d: () => T('25 ders tamamla', 'Complete 25 lessons'), ok: p => p.lessonsCompleted >= 25 },
];

// ---------- Seviye sistemi ----------
export const levelFor = xp => Math.floor(Math.sqrt(xp / 50)) + 1;
export const xpForLevel = l => 50 * (l - 1) * (l - 1);
export const levelProgress = xp => { const l = levelFor(xp); return (xp - xpForLevel(l)) / Math.max(1, xpForLevel(l + 1) - xpForLevel(l)); };

// ---------- Motivasyon ----------
export function dailyMotivation(p) {
  const lang = TARGETS[p.target].name();
  const m = {
    travel: [T('✈️ Her ders, yolculuğunda bir derdi daha azaltıyor. Bugün de bir adım!', '✈️ Every lesson removes one more worry from your trip. One more step today!'),
      T(`🧳 Bavul hazır değil ama ${lang} hazır olacak!`, `🧳 Your suitcase may not be ready, but your ${lang} will be!`)],
    career: [T('💼 Bir sonraki toplantında fark yaratacak cümleler bugün öğreniliyor.', "💼 The sentences that'll make a difference in your next meeting are learned today."),
      T(`📈 Kariyerine en iyi yatırım: günde ${p.dailyMinutes} dakika.`, `📈 Best investment in your career: ${p.dailyMinutes} minutes a day.`)],
    exam: [T('🎯 Sınav günü, bugünkü küçük çalışmalarının toplamı olacak.', "🎯 Exam day will be the sum of today's small efforts."),
      T('📝 Bir gün daha = bir puan daha. Devam!', '📝 One more day = one more point. Keep going!')],
    relocation: [T('🏡 Yeni evinde kendini evinde hissetmek dille başlar.', '🏡 Feeling at home in your new home starts with the language.'),
      T('🗝️ Her kelime yeni hayatının bir anahtarı.', '🗝️ Every word is a key to your new life.')],
    education: [T('📚 Bugünkü ders, yarınki derslerini kolaylaştıracak.', "📚 Today's lesson makes tomorrow's classes easier."),
      T('🎓 Akademik başarı tutarlılıkla gelir. Hadi!', "🎓 Academic success comes from consistency. Let's go!")],
    relationships: [T('❤️ Sevdiklerinle onların dilinde konuşmak paha biçilmez.', '❤️ Speaking to loved ones in their language is priceless.'),
      T('🤗 Bugün öğreneceğin bir cümle birini gülümsetebilir.', '🤗 A sentence you learn today could make someone smile.')],
    culture: [T('🎬 Altyazısız izleyeceğin o güne bir ders daha yaklaş.', '🎬 Get one lesson closer to watching without subtitles.'),
      T('🎵 Şarkıların sözlerini anlamaya başladığında bize teşekkür edersin.', "🎵 You'll thank us when you understand the lyrics.")],
    personal: [T('🧠 Beynin için bugünün egzersizi hazır!', "🧠 Today's workout for your brain is ready!"),
      T('🌱 Küçük adımlar, büyük değişim. Bugün de devam.', '🌱 Small steps, big change. Keep going today.')],
  }[p.goal] || [''];
  return m[Math.floor(Math.random() * m.length)];
}

export function afterLesson(acc, goal) {
  if (acc >= 0.95) return T('Kusursuz! Bu tempoyla hedefine erkenden ulaşacaksın. 🌟', "Flawless! At this pace you'll reach your goal early. 🌟");
  if (acc >= 0.75) return T(`Harika iş! ${GOALS[goal].title()} hedefine bir adım daha yaklaştın. 💪`, `Great job! One step closer to your ${GOALS[goal].title()} goal. 💪`);
  if (acc >= 0.5) return T('İyi gidiyorsun! Hatalar öğrenmenin ta kendisi — onları tekrar edeceğiz. 🙌', "Doing well! Mistakes are how you learn — we'll review them. 🙌");
  return T('Zor bir dersti ama bıraktın mı? Hayır! Yarın daha kolay gelecek. 🔥', "Tough one, but did you quit? No! It'll feel easier tomorrow. 🔥");
}

// ---------- Çevrimdışı yedek plan ----------
// UUID: iOS sürümü aynı kimlikleri kullanır
const uid = () => (crypto.randomUUID ? crypto.randomUUID() : 'xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx'.replace(/x/g, () => (Math.random() * 16 | 0).toString(16)));
export { uid };

export function fallbackPlan(p) {
  const topics = GOALS[p.goal].topics;
  const skills = p.skills.length ? p.skills : SKILL_ORDER;
  let si = 0;
  const units = [];
  // Latin olmayan alfabe + sıfırdan başlayan: önce alfabe ünitesi
  if (TARGETS[p.target].script === 'cyrillic' && p.level === 'beginner') {
    const parts = [
      ['Tanıdık harfler: А К М О Т', 'Familiar letters: А К М О Т', 'Cyrillic letters that look and sound like Latin ones: А, К, М, О, Т, Е; first words like кот, мама, там'],
      ['Yanıltıcı harfler: В Н Р С У Х', 'False friends: В Н Р С У Х', 'Cyrillic letters that look Latin but sound different: В, Н, Р, С, У, Х; words like нос, рот, сок'],
      ['Yeni şekiller: Б Г Д Л П И', 'New shapes: Б Г Д Л П И', 'New Cyrillic letters: Б, Г, Д, Л, П, И, З, Ф; words like дом, да, привет'],
      ['Özel sesler: Ж Ш Щ Ч Ц Ы', 'Special sounds: Ж Ш Щ Ч Ц Ы', 'Cyrillic letters for special sounds: Ж, Ш, Щ, Ч, Ц, Ы, Й; words like чай, школа, жить'],
      ['Ё Ю Я Э ve yumuşak işaret', 'Ё Ю Я Э and the soft sign', 'Cyrillic vowels Ё, Ю, Я, Э and the signs Ь, Ъ; words like я, люблю, это; reading first simple sentences'],
    ];
    units.push({ id: uid(), title: T('Alfabe', 'The Alphabet'), description: T('Kiril harflerini adım adım öğren', 'Learn the Cyrillic letters step by step'),
      lessons: parts.map(([tr, en, topic]) => ({ id: uid(), title: T(tr, en), skill: 'reading', topic, objectives: [], estimatedMinutes: p.dailyMinutes, completed: false, bestScore: null })) });
  }
  for (let u = units.length; u < 4; u++) {
    const lessons = [];
    for (let l = 0; l < 5; l++) {
      const topic = topics[(u * 5 + l) % topics.length];
      const skill = skills[si++ % skills.length];
      lessons.push({ id: uid(), title: `${SKILLS[skill].title()}: ${topic}`, skill, topic: `${topic} — level ${LEVELS[p.level].cefr}, unit ${u + 1}`,
        objectives: [], estimatedMinutes: p.dailyMinutes, completed: false, bestScore: null });
    }
    units.push({ id: uid(), title: T(`Ünite ${u + 1}`, `Unit ${u + 1}`), description: T(`${GOALS[p.goal].title()} odaklı temel beceriler`, `Core skills for ${GOALS[p.goal].title()}`), lessons });
  }
  return {
    title: T(`${TARGETS[p.target].name()} — ${GOALS[p.goal].title()} planın`, `${TARGETS[p.target].name()} — your ${GOALS[p.goal].title()} plan`),
    summary: T('Bu plan amacına göre hazırlanan temel bir plandır. Yapay zekâ bağlantısı kurulduğunda Ayarlar\'dan kişisel planını yeniden oluşturabilirsin.',
      'This is a basic plan based on your goal. Once AI is connected you can regenerate a fully personalized plan in Settings.'),
    weeklyFocus: topics.slice(0, 3), units, createdAt: Date.now(),
  };
}
