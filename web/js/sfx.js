// Ses efektleri: Web Audio ile anında sentezlenir (dosya indirmez, gecikme yok).
let ctx = null;
const enabled = () => localStorage.getItem('lp-sfx') !== '0';
export const sfxOn = enabled;
export const setSfx = on => localStorage.setItem('lp-sfx', on ? '1' : '0');

// iOS 17+: sessiz anahtarı açıkken de Web Audio duyulsun ("ambient" = sessiz modda kısılır)
try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch { /* desteklenmiyor */ }

function ac() {
  if (!ctx) {
    const C = window.AudioContext || window.webkitAudioContext;
    if (!C) return null;
    ctx = new C();
  }
  if (ctx.state !== 'running') ctx.resume().catch(() => {});
  return ctx;
}

// iOS Safari, ses bağlamını yalnızca bir dokunuş içinde başlayan sesle açar: sessiz bir tampon çal.
let unlocked = false;
function unlock() {
  const c = ac();
  if (!c) return;
  try {
    const b = c.createBuffer(1, 1, 22050), s = c.createBufferSource();
    s.buffer = b; s.connect(c.destination); s.start(0);
  } catch { /* yoksay */ }
  if (c.state === 'running') unlocked = true;
}

/** Tek nota: frekans, başlama gecikmesi, süre, dalga, ses */
function tone(c, freq, at, dur, type = 'sine', vol = 0.18, slideTo = null) {
  const t = c.currentTime + at;
  const o = c.createOscillator(), g = c.createGain();
  o.type = type;
  o.frequency.setValueAtTime(freq, t);
  if (slideTo) o.frequency.exponentialRampToValueAtTime(slideTo, t + dur);
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(vol, t + 0.012);
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  o.connect(g).connect(c.destination);
  o.start(t); o.stop(t + dur + 0.02);
}

const SOUNDS = {
  tap: c => tone(c, 880, 0, 0.05, 'triangle', 0.07),
  select: c => tone(c, 660, 0, 0.07, 'triangle', 0.1, 990),
  correct: c => { tone(c, 784, 0, 0.12, 'sine', 0.2); tone(c, 1175, 0.09, 0.22, 'sine', 0.2); },
  wrong: c => { tone(c, 220, 0, 0.16, 'square', 0.06, 180); tone(c, 165, 0.12, 0.22, 'square', 0.06, 140); },
  learn: c => { tone(c, 523, 0, 0.1, 'triangle', 0.12); tone(c, 784, 0.07, 0.16, 'triangle', 0.12); },
  combo: c => [880, 1109, 1319, 1760].forEach((f, i) => tone(c, f, i * 0.05, 0.12, 'sine', 0.13)),
  complete: c => [523, 659, 784, 1047, 1319].forEach((f, i) => tone(c, f, i * 0.09, i === 4 ? 0.5 : 0.18, 'triangle', 0.16)),
  start: c => { tone(c, 392, 0, 0.1, 'sine', 0.14); tone(c, 587, 0.08, 0.18, 'sine', 0.14); },
  micOn: c => tone(c, 740, 0, 0.09, 'sine', 0.14, 1110),
  micOff: c => tone(c, 1110, 0, 0.09, 'sine', 0.12, 700),
  send: c => tone(c, 600, 0, 0.09, 'sine', 0.1, 1200),
  receive: c => { tone(c, 988, 0, 0.07, 'sine', 0.09); tone(c, 1319, 0.06, 0.1, 'sine', 0.08); },
  ready: c => { tone(c, 659, 0, 0.1, 'sine', 0.12); tone(c, 988, 0.08, 0.2, 'sine', 0.12); },
};

export function sfx(name) {
  if (!enabled()) return;
  const c = ac();
  if (!c || !SOUNDS[name]) return;
  try { SOUNDS[name](c); } catch { /* sessiz */ }
}

// Uygulama arka plandan dönünce iOS bağlamı askıya alır: her dokunuşta yeniden aç.
const onGesture = () => { if (!enabled()) return; if (!unlocked || ctx?.state !== 'running') unlock(); };
for (const ev of ['pointerdown', 'touchend', 'keydown']) addEventListener(ev, onGesture, { capture: true, passive: true });
document.addEventListener('visibilitychange', () => { if (document.hidden) unlocked = false; });
