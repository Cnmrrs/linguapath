import Foundation

/// İki dilli basit yerelleştirme.
/// Kullanım: `T("Türkçe metin", "English text")`
/// Seçili arayüz dili App Group'ta tutulur; böylece widget'lar, Siri ve
/// Ekran Süresi eklentileri de aynı dili kullanır.
func T(_ tr: String, _ en: String) -> String {
    SharedStore.shared.appLanguage == .turkish ? tr : en
}
