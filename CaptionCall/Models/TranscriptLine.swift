import Foundation

struct TranscriptLine: Identifiable, Equatable {
    let id = UUID()
    let speaker: Speaker
    let text: String
    let date: Date

    enum Speaker: String {
        case local = "我"
        case remote = "对方"
        case system = "系统"
    }
}
