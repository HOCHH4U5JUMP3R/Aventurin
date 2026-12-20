import Foundation

/// One server a search runs against (upstream#85).
struct SearchSource {
    let serverID: String
    let userID: String
    let itemService: ItemsBackend
    let isActive: Bool
}
