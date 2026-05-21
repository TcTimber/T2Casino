import Foundation

// MARK: - Game Phase

enum GamePhase: Codable, Equatable {
    case dealing             // cards being dealt (animation in progress)
    case awaitingLastRound   // round 6 ready; waiting for "Last Round" banner acknowledgement
    case playing             // normal play
    case handScoring         // hand over, showing score breakdown before next hand
    case gameOver            // target score reached
}

// MARK: - Player Actions

/// All legal moves a player can make on their turn.
enum PlayerAction {
    /// Play a card from hand to capture table cards and/or builds.
    /// tableCards: flat list of individual table cards captured (across one or more groups).
    /// builds: any builds being captured simultaneously.
    case capture(handCard: Card, tableCards: [Card], builds: [Build])

    /// Place a hand card onto table cards to announce a build of targetValue.
    case build(handCard: Card, tableCards: [Card], targetValue: Int)

    /// Add a card from hand (+ optional table card) as a new group on an existing build (same targetValue, locks it).
    case extendBuild(handCard: Card, tableCard: Card?, buildID: UUID)

    /// Increase an existing unlocked build's value by adding a hand card.
    case increaseBuild(handCard: Card, buildID: UUID, newTargetValue: Int)

    /// Capture an existing build (plus any additional table cards of matching value).
    case captureBuild(handCard: Card, buildID: UUID, additionalTableCards: [Card])

    /// Place a card face-up on the table (only legal when player has no active build).
    case discard(card: Card)
}

// MARK: - Hand Score

struct HandScore: Codable {
    var playerID: UUID
    var mostCards: Int       // 3 pts, or 0 on a 26/26 tie
    var mostSpades: Int      // 1 pt (cannot tie — 13 spades total)
    var bigCasino: Int       // 2 pts
    var littleCasino: Int    // 1 pt
    var aces: Int            // 1 pt each (0–4)
    var sweeps: Int          // 1 pt each

    var total: Int { mostCards + mostSpades + bigCasino + littleCasino + aces + sweeps }

    // Convenience for display: base 11-point breakdown (excludes sweeps, which are bonus)
    var basePoints: Int { mostCards + mostSpades + bigCasino + littleCasino + aces }
}

// MARK: - Round Review

struct RoundEvent: Identifiable {
    let id = UUID()
    let description: String
    let boardAfter: [Card]
    let buildsAfter: [Build]
}

// MARK: - Game State

struct GameState {
    var players: [Player]              // index 0 = bottom seat, index 1 = top seat
    var deck: [Card]
    var tableCards: [Card]
    var builds: [Build]

    var currentPlayerIndex: Int        // whose turn it is
    var dealerIndex: Int               // who is dealing this hand
    var roundNumber: Int               // 1–6 within the current hand
    var handNumber: Int                // 1, 2, 3 …

    var phase: GamePhase
    var lastCapturerIndex: Int?        // last player to capture; gets remaining table cards at hand end

    var lastHandScores: [HandScore]    // scores from the most recently completed hand
    var settings: GameSettings

    // Round review
    var roundStartBoard: [Card] = []
    var roundStartBuilds: [Build] = []
    var roundEvents: [RoundEvent] = []

    // MARK: Computed helpers

    var currentPlayer: Player          { players[currentPlayerIndex] }
    var dealer: Player                 { players[dealerIndex] }
    var nonDealerIndex: Int            { dealerIndex == 0 ? 1 : 0 }
    var isLastRound: Bool              { roundNumber == 6 }
    var opponentIndex: Int             { currentPlayerIndex == 0 ? 1 : 0 }

    func playerOwnsABuild(_ playerIndex: Int) -> Bool {
        let pid = players[playerIndex].id
        return builds.contains { $0.ownerID == pid }
    }

    func buildOwnedBy(_ playerIndex: Int) -> Build? {
        let pid = players[playerIndex].id
        return builds.first { $0.ownerID == pid }
    }

    // MARK: Init

    init(settings: GameSettings) {
        self.settings = settings
        self.deck = []
        self.tableCards = []
        self.builds = []
        self.players = []
        self.currentPlayerIndex = 1
        self.dealerIndex = 0
        self.roundNumber = 0
        self.handNumber = 1
        self.phase = .dealing
        self.lastCapturerIndex = nil
        self.lastHandScores = []
    }
}
