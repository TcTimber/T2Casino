import Foundation

enum PlayerType: Codable {
    case human
    case ai
}

/// Which side of the landscape table this player sits on.
enum PlayerSeat: Int, Codable {
    case bottom = 0   // primary human player — hand displayed at bottom of screen
    case top    = 1   // opponent (AI or second human) — hand displayed at top
}

struct Player: Identifiable, Codable {
    let id: UUID
    let type: PlayerType
    let seat: PlayerSeat
    var name: String

    var hand: [Card]
    var capturedCards: [Card]
    var sweepCount: Int       // sweeps earned this hand
    var totalScore: Int       // cumulative score across all hands

    init(type: PlayerType, seat: PlayerSeat, name: String) {
        self.id = UUID()
        self.type = type
        self.seat = seat
        self.name = name
        self.hand = []
        self.capturedCards = []
        self.sweepCount = 0
        self.totalScore = 0
    }

    var capturedSpades: [Card]  { capturedCards.filter { $0.isSpade } }
    var capturedAces: [Card]    { capturedCards.filter { $0.isAce } }
    var hasBigCasino: Bool      { capturedCards.contains { $0.isBigCasino } }
    var hasLittleCasino: Bool   { capturedCards.contains { $0.isLittleCasino } }
    var isHuman: Bool           { type == .human }
}
