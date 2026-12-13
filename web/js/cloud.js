// Firebase katmanı: kimlik doğrulama (misafir, Google, Apple, e-posta) ve Firestore senkronizasyonu.
// Firebase yapılandırılmamışsa her şey yerel çalışır; bu modül hiçbir şey yüklemez.
import { firebaseConfig } from './firebase-config.js';
import { T } from './i18n.js';

const isLocalhost = ['localhost', '127.0.0.1'].includes(location.hostname);
const EMULATOR = isLocalhost && new URLSearchParams(location.search).has('emulator');
const config = EMULATOR ? { apiKey: 'demo-key', authDomain: 'localhost', projectId: 'demo-linguapath', appId: 'demo' } : firebaseConfig;

export const enabled = !!config?.apiKey && !!config?.projectId;

let A = null, F = null; // auth & firestore modülleri
let auth = null, db = null;
let unsubDoc = null;
let saveTimer = null, pending = null;
export const deviceId = sessionStorage.getItem('lp-device') || (() => { const v = Math.random().toString(36).slice(2, 10); sessionStorage.setItem('lp-device', v); return v; })();

export const state = { ready: !enabled, user: null, syncing: false, lastSync: null, error: null };

export class AuthError extends Error {
  constructor(code, fallback) { super(authMessage(code, fallback)); this.code = code; }
}

function authMessage(code, fallback) {
  const m = {
    'auth/invalid-email': T('E-posta adresi geçersiz.', 'That email address is invalid.'),
    'auth/missing-email': T('E-posta adresini yaz.', 'Enter your email address.'),
    'auth/missing-password': T('Şifreni yaz.', 'Enter your password.'),
    'auth/weak-password': T('Şifre en az 6 karakter olmalı.', 'Password must be at least 6 characters.'),
    'auth/email-already-in-use': T('Bu e-posta ile zaten bir hesap var. Giriş yapmayı dene.', 'An account already exists with this email. Try signing in.'),
    'auth/invalid-credential': T('E-posta veya şifre hatalı.', 'Incorrect email or password.'),
    'auth/wrong-password': T('E-posta veya şifre hatalı.', 'Incorrect email or password.'),
    'auth/user-not-found': T('Bu e-posta ile kayıtlı hesap yok.', 'No account found for this email.'),
    'auth/too-many-requests': T('Çok fazla deneme yapıldı. Biraz bekleyip tekrar dene.', 'Too many attempts. Wait a bit and try again.'),
    'auth/network-request-failed': T('İnternet bağlantısı yok gibi görünüyor.', 'Looks like you are offline.'),
    'auth/popup-closed-by-user': T('Giriş penceresi kapatıldı.', 'The sign-in window was closed.'),
    'auth/cancelled-popup-request': T('Giriş penceresi kapatıldı.', 'The sign-in window was closed.'),
    'auth/unauthorized-domain': T('Bu alan adı Firebase\'de yetkili değil (Authentication → Settings → Authorized domains).', 'This domain is not authorized in Firebase (Authentication → Settings → Authorized domains).'),
    'auth/operation-not-allowed': T('Bu giriş yöntemi Firebase\'de etkin değil.', 'This sign-in method is not enabled in Firebase.'),
    'auth/admin-restricted-operation': T('Misafir girişi Firebase\'de etkin değil (Anonymous).', 'Guest sign-in is not enabled in Firebase (Anonymous).'),
    'auth/requires-recent-login': T('Güvenlik için çıkış yapıp tekrar giriş yap, sonra yeniden dene.', 'For security, sign out and back in, then try again.'),
    'auth/account-exists-with-different-credential': T('Bu e-posta başka bir giriş yöntemiyle kayıtlı. O yöntemle giriş yap.', 'This email is registered with another sign-in method. Use that one.'),
    'auth/provider-already-linked': T('Bu hesap zaten bağlı.', 'This account is already linked.'),
    'not-configured': T('Hesap sistemi henüz kurulmadı. Şimdilik hesapsız devam edebilirsin.', "Accounts aren't set up yet. You can continue without an account for now."),
  };
  return m[code] || fallback || T('Bir şeyler ters gitti. Tekrar dene.', 'Something went wrong. Please try again.');
}

const wrap = async fn => {
  if (!enabled) throw new AuthError('not-configured');
  let res;
  try { res = await fn(); } catch (e) { if (e instanceof AuthError) throw e; throw new AuthError(e.code, e.message); }
  // Hesap bağlama (misafir → kalıcı) onAuthStateChanged tetiklemez; durumu elle yenile.
  if (auth?.currentUser) { state.user = describe(auth.currentUser); handlers.user(state.user); }
  return res;
};

// ---------------------------------------------------------------------
// Başlatma
// ---------------------------------------------------------------------
let handlers = { user: () => {}, remote: () => {}, status: () => {} };

export async function init(h) {
  handlers = { ...handlers, ...h };
  if (!enabled) return;
  // Tarayıcıdan verilerin (oturum dahil) silinmemesini iste
  try { navigator.storage?.persist?.(); } catch { /* yoksay */ }
  const base = '../vendor/firebase/';
  const load = () => Promise.all([import(base + 'firebase-app.js'), import(base + 'firebase-auth.js'), import(base + 'firebase-firestore.js')]);
  let mods;
  try { mods = await load(); } catch { await new Promise(r => setTimeout(r, 800)); mods = await load(); } // bir kez yeniden dene
  const [appMod, authMod, fsMod] = mods;
  A = authMod; F = fsMod;
  const app = appMod.initializeApp(config);
  auth = A.initializeAuth(app, { persistence: [A.indexedDBLocalPersistence, A.browserLocalPersistence], popupRedirectResolver: A.browserPopupRedirectResolver });
  auth.languageCode = document.documentElement.lang || 'tr';
  let localCache;
  try { localCache = F.persistentLocalCache({ tabManager: F.persistentMultipleTabManager() }); } catch { localCache = undefined; }
  db = F.initializeFirestore(app, { ignoreUndefinedProperties: true, ...(localCache ? { localCache } : {}) });
  if (EMULATOR) {
    A.connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
    F.connectFirestoreEmulator(db, '127.0.0.1', 8080);
  }
  if (localStorage.getItem('lp-auth-redirect')) {
    localStorage.removeItem('lp-auth-redirect');
    A.getRedirectResult(auth).catch(e => handlers.status({ error: new AuthError(e.code, e.message).message }));
  }
  A.onAuthStateChanged(auth, user => {
    state.user = user ? describe(user) : null;
    state.ready = true;
    watchDoc(user);
    handlers.user(state.user);
  });
}

function describe(u) {
  const provider = u.isAnonymous ? 'guest' : (u.providerData[0]?.providerId || 'password');
  return { uid: u.uid, isGuest: u.isAnonymous, email: u.email || u.providerData.find(p => p.email)?.email || null,
    name: u.displayName || u.providerData.find(p => p.displayName)?.displayName || null, photo: u.photoURL || null, provider };
}

export const setLanguage = l => { if (auth) auth.languageCode = l; };

// ---------------------------------------------------------------------
// Giriş yöntemleri
// ---------------------------------------------------------------------
export const continueAsGuest = () => wrap(() => A.signInAnonymously(auth));

const standalone = () => matchMedia('(display-mode: standalone)').matches || navigator.standalone;

async function withProvider(provider, credentialFromError) {
  const cur = auth.currentUser;
  // Önce açılır pencere: iOS/Safari'de yönlendirme (redirect) akışı depolama bölümlemesi yüzünden
  // sık sık oturumsuz geri döner. Yalnızca pencere açılamazsa yönlendirmeye düş.
  try {
    if (cur?.isAnonymous) {
      // Misafir hesabını kalıcı hesaba yükselt: uid ve tüm veriler aynı kalır.
      return await A.linkWithPopup(cur, provider);
    }
    return await A.signInWithPopup(auth, provider);
  } catch (e) {
    if (e.code === 'auth/credential-already-in-use' || e.code === 'auth/email-already-in-use') {
      // Bu hesap zaten var: ona giriş yap (misafir verisi, hesapta veri yoksa taşınır).
      const cred = credentialFromError(e);
      if (cred) return A.signInWithCredential(auth, cred);
    }
    if (e.code === 'auth/popup-blocked' || e.code === 'auth/operation-not-supported-in-this-environment' || (standalone() && e.code === 'auth/internal-error')) {
      localStorage.setItem('lp-auth-redirect', '1');
      return cur?.isAnonymous ? A.linkWithRedirect(cur, provider) : A.signInWithRedirect(auth, provider);
    }
    throw e;
  }
}

export const signInWithGoogle = () => wrap(() => {
  const p = new A.GoogleAuthProvider();
  p.setCustomParameters({ prompt: 'select_account' });
  return withProvider(p, e => A.GoogleAuthProvider.credentialFromError(e));
});

export const signInWithApple = () => wrap(() => {
  const p = new A.OAuthProvider('apple.com');
  p.addScope('email'); p.addScope('name');
  p.setCustomParameters({ locale: document.documentElement.lang || 'tr' });
  return withProvider(p, e => A.OAuthProvider.credentialFromError(e));
});

export const signUpWithEmail = (email, password, name) => wrap(async () => {
  const cur = auth.currentUser;
  let res;
  if (cur?.isAnonymous) res = await A.linkWithCredential(cur, A.EmailAuthProvider.credential(email.trim(), password));
  else res = await A.createUserWithEmailAndPassword(auth, email.trim(), password);
  if (name?.trim()) await A.updateProfile(res.user, { displayName: name.trim() });
  return res;
});

export const signInWithEmail = (email, password) => wrap(() => A.signInWithEmailAndPassword(auth, email.trim(), password));
export const resetPassword = email => wrap(() => A.sendPasswordResetEmail(auth, email.trim()));

export async function signOut() {
  await flush();
  if (auth) await A.signOut(auth);
}

export const deleteAccount = () => wrap(async () => {
  const u = auth.currentUser;
  if (!u) return;
  const ref = F.doc(db, 'users', u.uid);
  const sessions = await F.getDocs(F.collection(ref, 'sessions'));
  const docs = [...sessions.docs.map(d => d.ref), F.doc(ref, 'private', 'settings'), ref];
  for (let i = 0; i < docs.length; i += 450) {
    const b = F.writeBatch(db);
    docs.slice(i, i + 450).forEach(r => b.delete(r));
    await b.commit();
  }
  if (unsubDoc) { unsubDoc(); unsubDoc = null; }
  await u.delete();
});

// ---------------------------------------------------------------------
// Veri: users/{uid} (profil, plan, ilerleme) + private/settings (API anahtarları) + sessions (geçmiş)
// ---------------------------------------------------------------------
const clean = v => JSON.parse(JSON.stringify(v ?? null));

const timeoutAfter = (ms, v = null) => new Promise(r => setTimeout(() => r(v), ms));
// Sunucudan oku; ağ yavaşsa birkaç saniye sonra cihazdaki Firestore önbelleğine düş.
const readDoc = (ref, ms) => Promise.race([
  F.getDoc(ref).catch(() => F.getDocFromCache(ref).catch(() => null)),
  timeoutAfter(ms).then(() => F.getDocFromCache(ref).catch(() => null)),
]);

export async function loadUserData(uid, ms = 6000) {
  const ref = F.doc(db, 'users', uid);
  const [main, priv] = await Promise.all([readDoc(ref, ms), readDoc(F.doc(ref, 'private', 'settings'), ms)]);
  return { data: main?.exists() ? main.data() : null, settings: priv?.exists() ? priv.data() : null };
}

function watchDoc(user) {
  if (unsubDoc) { unsubDoc(); unsubDoc = null; }
  if (!user) return;
  unsubDoc = F.onSnapshot(F.doc(db, 'users', user.uid), snap => {
    if (!snap.exists() || snap.metadata.hasPendingWrites) return;
    const d = snap.data();
    if (d.device === deviceId) return; // kendi yazdığımız
    handlers.remote(d);
  }, () => {});
}

function status(patch) { Object.assign(state, patch); handlers.status(state); }

/** Ana belgeyi kısa bir gecikmeyle kaydeder (art arda gelen değişiklikler tek yazıma iner). */
export function save(snapshot) {
  if (!enabled || !auth?.currentUser) return;
  pending = snapshot;
  clearTimeout(saveTimer);
  saveTimer = setTimeout(flush, 900);
}

export async function flush() {
  clearTimeout(saveTimer);
  if (!pending || !auth?.currentUser) return;
  const snap = pending; pending = null;
  status({ syncing: true, error: null });
  try {
    await F.setDoc(F.doc(db, 'users', auth.currentUser.uid), {
      profile: clean(snap.profile), plan: clean(snap.plan), plans: clean(snap.plans || {}), progress: clean(snap.progress),
      device: deviceId, rev: Date.now(), updatedAt: F.serverTimestamp(), schema: 1,
    });
    status({ syncing: false, lastSync: Date.now() });
  } catch (e) {
    status({ syncing: false, error: e.message });
  }
}

export async function saveSettings(settings) {
  if (!enabled || !auth?.currentUser) return;
  try {
    await F.setDoc(F.doc(db, 'users', auth.currentUser.uid, 'private', 'settings'), { ...clean(settings), updatedAt: F.serverTimestamp() }, { merge: true });
  } catch { /* çevrimdışıyken Firestore kuyruğa alır */ }
}

export async function logSession(entry) {
  if (!enabled || !auth?.currentUser) return;
  try {
    await F.addDoc(F.collection(db, 'users', auth.currentUser.uid, 'sessions'), { ...clean(entry), at: F.serverTimestamp(), device: deviceId });
  } catch { /* yoksay */ }
}

export const isEmulator = EMULATOR;
