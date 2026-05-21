import Foundation

enum GameMode: String, Codable, CaseIterable {
    case humanVsAI    = "vs Computer"
    case humanVsHuman = "2 Players"
}

enum GameVariant: String, Codable, CaseIterable {
    case standard = "Standard"
    case china    = "China"
}

struct GameSettings: Codable {
    var gameMode: GameMode
    var variant: GameVariant
    var targetScore: Int

    static let minimumTargetScore = 21

    init(gameMode: GameMode = .humanVsAI, variant: GameVariant = .standard, targetScore: Int = 21) {
        self.gameMode = gameMode
        self.variant = variant
        self.targetScore = max(targetScore, GameSettings.minimumTargetScore)
    }
}
