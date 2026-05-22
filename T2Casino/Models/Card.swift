import Foundation

enum Suit: String, CaseIterable, Codable {
    case hearts, diamonds, clubs, spades

    var symbol: String {
        switch self {
        case .hearts:   return "♥"
        case .diamonds: return "♦"
        case .clubs:    return "♣"
        case .spades:   return "♠"
        }
    }

    var isRed: Bool { self == .hearts || self == .diamonds }

    var initial: String {
        switch self {
        case .hearts:   return "h"
        case .diamonds: return "d"
        case .clubs:    return "c"
        case .spades:   return "s"
        }
    }
}

enum Rank: Int, CaseIterable, Codable, Comparable {
    case ace = 1
    case two, three, four, five, six, seven, eight, nine, ten
    case jack, queen, king

    static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }

    var isFaceCard: Bool { rawValue > 10 }

    var displayName: String {
        switch self {
        case .ace:   return "A"
        case .jack:  return "J"
        case .queen: return "Q"
        case .king:  return "K"
        default:     return "\(rawValue)"
        }
    }

    // Value for capture/build purposes. Ace = 1 always. Face cards = 0 (pair-only, no build use).
    var captureValue: Int { rawValue <= 10 ? rawValue : 0 }
}

struct Card: Identifiable, Hashable, Codable {
    let id: UUID
    let suit: Suit
    let rank: Rank

    init(suit: Suit, rank: Rank) {
        self.id = UUID()
        self.suit = suit
        self.rank = rank
    }

    var isFaceCard: Bool     { rank.isFaceCard }
    var captureValue: Int    { rank.captureValue }
    var isBigCasino: Bool    { suit == .diamonds && rank == .ten }
    var isLittleCasino: Bool { suit == .spades && rank == .two }
    var isAce: Bool          { rank == .ace }
    var isSpade: Bool        { suit == .spades }

    var displayName: String  { "\(rank.displayName)\(suit.symbol)" }
    var bannerName: String   { "\(rank.displayName)\(suit.initial)" }

    // Sprite asset name convention: "card_1_hearts", "card_13_spades", etc.
    var assetName: String    { "card_\(rank.rawValue)_\(suit.rawValue)" }

    static func standardDeck() -> [Card] {
        var deck: [Card] = []
        for suit in Suit.allCases {
            for rank in Rank.allCases {
                deck.append(Card(suit: suit, rank: rank))
            }
        }
        return deck.shuffled()
    }
}
