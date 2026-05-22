import Foundation
import Combine

/// GameEngine owns the entire game state and is the single point of truth.
/// The UI (GameScene) reads `state` via @Published and calls the apply/action methods.
/// The AI reads the state and returns a PlayerAction, which the engine applies.
final class GameEngine: ObservableObject {

    @Published var state: GameState
    @Published var pendingActionChoices: [ActionChoice] = []

    struct ActionChoice: Identifiable {
        let id = UUID()
        let label: String
        let action: PlayerAction
    }

    // Posted after any state change so the scene can animate/update.
    let actionApplied = PassthroughSubject<PlayerAction, Never>()
    let forfeitOccurred = PassthroughSubject<Int, Never>()       // losing player index
    let lastRoundTriggered = PassthroughSubject<Void, Never>()   // show banner

    init(settings: GameSettings) {
        state = GameState(settings: settings)
    }

    // MARK: - New Game / New Hand

    func newGame(settings: GameSettings) {
        state = GameState(settings: settings)
        state.players = makePlayers(for: settings.gameMode)
        state.dealerIndex = Int.random(in: 0...1)
        state.currentPlayerIndex = state.nonDealerIndex
        dealHand()
    }

    private func makePlayers(for mode: GameMode) -> [Player] {
        switch mode {
        case .humanVsAI:
            return [
                Player(type: .human, seat: .bottom, name: "Player"),
                Player(type: .ai,    seat: .top,    name: "Computer")
            ]
        case .humanVsHuman:
            return [
                Player(type: .human, seat: .bottom, name: "Player 1"),
                Player(type: .human, seat: .top,    name: "Player 2")
            ]
        }
    }

    private func dealHand() {
        state.deck = Card.standardDeck()
        state.tableCards = []
        state.builds = []
        state.roundNumber = 1
        state.lastCapturerIndex = nil
        state.phase = .dealing

        for i in state.players.indices {
            state.players[i].hand = []
            state.players[i].capturedCards = []
            state.players[i].sweepCount = 0
        }

        dealRound(isFirstRound: true)
    }

    private func dealRound(isFirstRound: Bool) {
        // Deal 4 cards to each player (non-dealer first)
        let order = [state.nonDealerIndex, state.dealerIndex]
        for idx in order {
            let cards = drawFromDeck(count: 4)
            state.players[idx].hand.append(contentsOf: cards)
        }

        // First round only: deal 4 face-up table cards
        if isFirstRound {
            state.tableCards = drawFromDeck(count: 4)
        }

        // Snapshot for round review
        state.roundStartBoard = state.tableCards
        state.roundStartBuilds = state.builds
        state.roundEvents = []

        // Non-dealer always leads each round
        state.currentPlayerIndex = state.nonDealerIndex

        if state.roundNumber == 6 {
            // Signal UI to show "Last Round" banner; play resumes after acknowledgement
            state.phase = .awaitingLastRound
            lastRoundTriggered.send()
        } else {
            state.phase = .playing
        }
    }

    private func drawFromDeck(count: Int) -> [Card] {
        let n = min(count, state.deck.count)
        let drawn = Array(state.deck.prefix(n))
        state.deck.removeFirst(n)
        return drawn
    }

    // MARK: - Last Round Acknowledgement

    /// Called by the UI after the player dismisses the "Last Round" banner.
    func acknowledgeLastRound() {
        guard state.phase == .awaitingLastRound else { return }
        state.phase = .playing
    }

    // MARK: - Apply Player Action

    func applyAction(_ action: PlayerAction) {
        guard state.phase == .playing else { return }
        let idx = state.currentPlayerIndex

        switch action {
        case .capture(let handCard, let tableCards, let builds):
            applyCapture(handCard: handCard, tableCards: tableCards, builds: builds, playerIndex: idx)

        case .build(let handCard, let tableCards, let targetValue):
            let result = BuildValidator.canCreateBuild(
                handCard: handCard, tableCards: tableCards,
                targetValue: targetValue, playerHand: state.players[idx].hand,
                existingBuilds: state.builds, playerID: state.players[idx].id)
            if result.isValid {
                applyBuild(handCard: handCard, tableCards: tableCards, targetValue: targetValue, playerIndex: idx)
            } else if result.errorMessage?.hasPrefix("CHEAT") == true {
                triggerForfeit(losingPlayerIndex: idx)
                return
            }

        case .extendBuild(let handCard, let tableCard, let buildID):
            guard let build = state.builds.first(where: { $0.id == buildID }) else { return }
            let result = BuildValidator.canExtendBuild(
                build: build, handCard: handCard, tableCard: tableCard,
                playerHand: state.players[idx].hand)
            if result.isValid {
                applyExtendBuild(handCard: handCard, tableCard: tableCard, buildID: buildID, playerIndex: idx)
            } else if result.errorMessage?.hasPrefix("CHEAT") == true {
                triggerForfeit(losingPlayerIndex: idx)
                return
            }

        case .increaseBuild(let handCard, let buildID, let newTargetValue):
            guard let build = state.builds.first(where: { $0.id == buildID }) else { return }
            let result = BuildValidator.canIncreaseBuild(
                build: build, handCard: handCard, playerHand: state.players[idx].hand)
            if result.isValid {
                applyIncreaseBuild(handCard: handCard, buildID: buildID, newTargetValue: newTargetValue, playerIndex: idx)
            } else if result.errorMessage?.hasPrefix("CHEAT") == true {
                triggerForfeit(losingPlayerIndex: idx)
                return
            }

        case .captureBuild(let handCard, let buildID, let additionalTableCards):
            guard let build = state.builds.first(where: { $0.id == buildID }) else { return }
            let result = BuildValidator.canCaptureBuild(
                build: build, handCard: handCard, additionalTableCards: additionalTableCards)
            if result.isValid {
                applyCaptureBuild(handCard: handCard, buildID: buildID,
                                  additionalTableCards: additionalTableCards, playerIndex: idx)
            }

        case .discard(let card):
            guard canDiscard(playerIndex: idx) else { return }
            applyDiscard(card: card, playerIndex: idx)
        }

        // Record for round review
        state.roundEvents.append(RoundEvent(
            description: Self.describeAction(action, playerName: state.players[idx].name),
            boardAfter: state.tableCards,
            buildsAfter: state.builds
        ))

        actionApplied.send(action)
        advanceTurn()
    }

    static func describeAction(_ action: PlayerAction, playerName: String) -> String {
        switch action {
        case .capture(let handCard, let tableCards, let builds):
            let targets = tableCards.map { $0.displayName } + builds.map { "Build \($0.targetValue)" }
            return "\(playerName) captures \(targets.joined(separator: ", ")) with \(handCard.displayName)"
        case .build(let handCard, let tableCards, let targetValue):
            let cards = tableCards.map { $0.displayName }.joined(separator: "+")
            return "\(playerName) builds \(targetValue) (\(handCard.displayName)+\(cards))"
        case .extendBuild(let handCard, let tableCard, _):
            if let tc = tableCard {
                return "\(playerName) extends build with \(handCard.displayName)+\(tc.displayName)"
            }
            return "\(playerName) adds \(handCard.displayName) to build"
        case .increaseBuild(let handCard, _, let newTarget):
            return "\(playerName) increases build to \(newTarget) with \(handCard.displayName)"
        case .captureBuild(let handCard, _, let additional):
            let extras = additional.isEmpty ? "" : " + \(additional.map { $0.displayName }.joined(separator: ", "))"
            return "\(playerName) captures build with \(handCard.displayName)\(extras)"
        case .discard(let card):
            return "\(playerName) discards \(card.displayName)"
        }
    }

    // MARK: - Action Implementations

    private func applyCapture(handCard: Card, tableCards: [Card], builds: [Build], playerIndex: Int) {
        removeFromHand(handCard, playerIndex: playerIndex)

        var captured = [handCard] + tableCards
        for build in builds {
            captured.append(contentsOf: build.allCards)
            state.builds.removeAll { $0.id == build.id }
        }

        let capturedIDs = Set(tableCards.map { $0.id })
        state.tableCards.removeAll { capturedIDs.contains($0.id) }

        state.players[playerIndex].capturedCards.append(contentsOf: captured)
        state.lastCapturerIndex = playerIndex

        let didCaptureSomething = !tableCards.isEmpty || !builds.isEmpty
        if didCaptureSomething && state.tableCards.isEmpty && state.builds.isEmpty {
            state.players[playerIndex].sweepCount += 1
        }
    }

    private func applyBuild(handCard: Card, tableCards: [Card], targetValue: Int, playerIndex: Int) {
        removeFromHand(handCard, playerIndex: playerIndex)

        let tableIDs = Set(tableCards.map { $0.id })
        state.tableCards.removeAll { tableIDs.contains($0.id) }

        let isPairBuild = handCard.captureValue == targetValue &&
                          tableCards.allSatisfy { $0.captureValue == targetValue }
        var cardGroups: [[Card]] = isPairBuild
            ? [[handCard]] + tableCards.map { [$0] }
            : [[handCard] + tableCards]

        // Auto-absorb any remaining table cards whose value matches the build
        let matchingCards = state.tableCards.filter { !$0.isFaceCard && $0.captureValue == targetValue }
        for card in matchingCards {
            cardGroups.append([card])
            state.tableCards.removeAll { $0.id == card.id }
        }

        let newBuild = Build(
            cardGroups: cardGroups,
            targetValue: targetValue,
            ownerID: state.players[playerIndex].id
        )
        state.builds.append(newBuild)
    }

    private func applyExtendBuild(handCard: Card, tableCard: Card?, buildID: UUID, playerIndex: Int) {
        removeFromHand(handCard, playerIndex: playerIndex)
        if let tableCard {
            state.tableCards.removeAll { $0.id == tableCard.id }
        }

        guard let i = state.builds.firstIndex(where: { $0.id == buildID }) else { return }
        var group = [handCard]
        if let tableCard { group.append(tableCard) }
        state.builds[i].addGroup(group)
        state.builds[i].ownerID = state.players[playerIndex].id
    }

    private func applyIncreaseBuild(handCard: Card, buildID: UUID, newTargetValue: Int, playerIndex: Int) {
        removeFromHand(handCard, playerIndex: playerIndex)

        guard let i = state.builds.firstIndex(where: { $0.id == buildID }) else { return }
        state.builds[i].increaseValue(addingCard: handCard, newTargetValue: newTargetValue)
        state.builds[i].ownerID = state.players[playerIndex].id
    }

    private func applyCaptureBuild(handCard: Card, buildID: UUID, additionalTableCards: [Card], playerIndex: Int) {
        guard let build = state.builds.first(where: { $0.id == buildID }) else { return }
        removeFromHand(handCard, playerIndex: playerIndex)
        state.builds.removeAll { $0.id == buildID }

        let additionalIDs = Set(additionalTableCards.map { $0.id })
        state.tableCards.removeAll { additionalIDs.contains($0.id) }

        let captured = [handCard] + build.allCards + additionalTableCards
        state.players[playerIndex].capturedCards.append(contentsOf: captured)
        state.lastCapturerIndex = playerIndex

        if state.tableCards.isEmpty && state.builds.isEmpty {
            state.players[playerIndex].sweepCount += 1
        }
    }

    private func applyDiscard(card: Card, playerIndex: Int) {
        removeFromHand(card, playerIndex: playerIndex)
        state.tableCards.append(card)
    }

    // MARK: - Turn Advancement

    private func advanceTurn() {
        if state.settings.variant == .china {
            advanceTurnChina()
            return
        }

        let handsEmpty = state.players.allSatisfy { $0.hand.isEmpty }

        guard handsEmpty else {
            state.currentPlayerIndex = state.opponentIndex
            return
        }

        if state.roundNumber < 6 {
            state.roundNumber += 1
            dealRound(isFirstRound: false)
        } else {
            finishHand()
        }
    }

    private func advanceTurnChina() {
        state.currentPlayerIndex = state.opponentIndex

        // Draw 1 card only when hand is below 4 and deck has cards
        if state.players[state.currentPlayerIndex].hand.count < 4 && !state.deck.isEmpty {
            let drawn = drawFromDeck(count: 1)
            state.players[state.currentPlayerIndex].hand.append(contentsOf: drawn)

            if state.deck.isEmpty {
                state.phase = .awaitingLastRound
                lastRoundTriggered.send()
                return
            }
        }

        let handsEmpty = state.players.allSatisfy { $0.hand.isEmpty }
        if handsEmpty {
            finishHand()
        }
    }

    // MARK: - Hand End

    private func finishHand() {
        // Last capturer takes all remaining table cards and build cards
        if let lastIdx = state.lastCapturerIndex {
            state.players[lastIdx].capturedCards.append(contentsOf: state.tableCards)
            for build in state.builds {
                state.players[lastIdx].capturedCards.append(contentsOf: build.allCards)
            }
        }
        state.tableCards = []
        state.builds = []

        let scores = ScoreCalculator.calculateHandScores(players: state.players)
        state.lastHandScores = scores

        for score in scores {
            guard let idx = state.players.firstIndex(where: { $0.id == score.playerID }) else { continue }
            state.players[idx].totalScore += score.total
        }

        state.phase = .handScoring
    }

    func startNextHand() {
        let gameWon = state.players.contains { $0.totalScore >= state.settings.targetScore }
        if gameWon {
            state.phase = .gameOver
            return
        }
        state.dealerIndex = state.dealerIndex == 0 ? 1 : 0
        state.currentPlayerIndex = state.nonDealerIndex
        state.handNumber += 1
        dealHand()
    }

    // MARK: - Forfeit

    private func triggerForfeit(losingPlayerIndex: Int) {
        state.phase = .gameOver
        forfeitOccurred.send(losingPlayerIndex)
    }

    // MARK: - Validation Helpers (for UI)

    func canDiscard(playerIndex: Int) -> Bool {
        !state.playerOwnsABuild(playerIndex)
    }

    func validCaptureGroups(for card: Card) -> [CaptureGroup] {
        CaptureValidator.validCaptureGroups(
            card: card,
            tableCards: state.tableCards,
            builds: state.builds
        )
    }

    // MARK: - Private Helpers

    private func removeFromHand(_ card: Card, playerIndex: Int) {
        state.players[playerIndex].hand.removeAll { $0.id == card.id }
    }
}
