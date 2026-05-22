import Foundation

struct ScoreCalculator {

    /// Compute the HandScore for each player at end of a hand.
    /// players[0] and players[1] must have their capturedCards and sweepCount set.
    static func calculateHandScores(players: [Player]) -> [HandScore] {
        precondition(players.count == 2, "Casino is a 2-player game")
        let p0 = players[0]
        let p1 = players[1]

        var s0 = HandScore(playerID: p0.id,
                           mostCards: 0, mostSpades: 0,
                           bigCasino: 0, littleCasino: 0,
                           aces: 0, sweeps: 0)
        var s1 = HandScore(playerID: p1.id,
                           mostCards: 0, mostSpades: 0,
                           bigCasino: 0, littleCasino: 0,
                           aces: 0, sweeps: 0)

        // Most cards — 3 pts; tie (26/26) → no point
        switch p0.capturedCards.count.compare(to: p1.capturedCards.count) {
        case .greater: s0.mostCards = 3
        case .less:    s1.mostCards = 3
        case .equal:   break   // no point awarded
        }

        // Most spades — 1 pt; cannot tie (13 spades total)
        switch p0.capturedSpades.count.compare(to: p1.capturedSpades.count) {
        case .greater: s0.mostSpades = 1
        case .less:    s1.mostSpades = 1
        case .equal:   break   // should never happen
        }

        // Big Casino (10♦) — 2 pts
        if p0.hasBigCasino    { s0.bigCasino = 2 }
        if p1.hasBigCasino    { s1.bigCasino = 2 }

        // Little Casino (2♠) — 1 pt
        if p0.hasLittleCasino { s0.littleCasino = 1 }
        if p1.hasLittleCasino { s1.littleCasino = 1 }

        // Aces — 1 pt each
        s0.aces = p0.capturedAces.count
        s1.aces = p1.capturedAces.count

        // Sweeps — 1 pt each
        s0.sweeps = p0.sweepCount
        s1.sweeps = p1.sweepCount

        return [s0, s1]
    }
}

// MARK: - Int comparison helper

private enum ComparisonResult { case greater, less, equal }

private extension Int {
    func compare(to other: Int) -> ComparisonResult {
        if self > other { return .greater }
        if self < other { return .less }
        return .equal
    }
}
