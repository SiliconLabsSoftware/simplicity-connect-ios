import Foundation

/// One line in the Home “console”; `id` is for SwiftUI `ForEach` (new UUID per message, not log identity).
struct LogMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isFromDevice: Bool
    let timestamp = Date()
}
