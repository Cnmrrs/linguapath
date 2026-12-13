// İki dilli basit yerelleştirme: T("Türkçe", "English")
let lang = (navigator.language || 'tr').toLowerCase().startsWith('tr') ? 'tr' : 'en';

export const getLang = () => lang;
export function setLang(l) {
  lang = l === 'en' ? 'en' : 'tr';
  document.documentElement.lang = lang;
}
export const T = (tr, en) => (lang === 'tr' ? tr : en);
