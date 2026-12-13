import Foundation
import Observation

/// Siri, widget ve bildirimlerden gelen yönlendirmeleri taşır.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    enum Route: Equatable {
        case lesson
        case tutor
        case stats
    }

    var pending: Route?

    /// linguapath://lesson, linguapath://tutor, linguapath://stats
    func handle(_ url: URL) {
        guard url.scheme == "linguapath" else { return }
        switch url.host {
        case "lesson": pending = .lesson
        case "tutor": pending = .tutor
        case "stats": pending = .stats
        default: break
        }
    }
}
