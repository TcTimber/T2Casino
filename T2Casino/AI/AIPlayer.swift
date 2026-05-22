import Foundation

/// Competitive AI decision-maker for Casino.
///
/// Priority order:
///   1. Must resolve an active build if owner (capture or extend)
///   2. Sweep the table (highest prestige move)
///   3. Capture a build (especially if opponent owns it)
///   4. Best scoring capture (Big Casino > Little Casino > Aces > spades > most cards)
///   5. Create a build targeting a high-value card
///   6. Discard the least valuable card
struct AIPlayer {

    static func chooseAction(state: GameState, playerIndex: Int) -> PlayerAction {
        let player = state.players[playerIndex]
        let opponentIndex = playerIndex == 0 ? 1 : 0
        let ownBuild = state.buildOwnedBy(playerIndex)
        let opponentBuild = state.buildOwnedBy(opponentIndex)

        // 1. If this player owns a build, must act on it
        if let build = ownBuild {
            return resolveBuild(build: build, player: player, state: state)
        }

        // 2. Sweep
        if let sweep = findSweep(player: player, state: state) {
            return sweep
        }

        // 3. Capture opponent's build
        if let build = opponentBuild,
           let stealAction = tryCaptureExistingBuild(build: build, player: player, state: state) {
            return stealAction
        }

        // 3b. Increase opponent's unlocked build to take ownership
        if let build = opponentBuild,
           !build.isLocked,
           let increaseAction = tryIncreaseOpponentBuild(build: build, player: player) {
            return increaseAction
        }

        // 4. Best regular capture
        if let capture = bestRegularCapture(player: player, state: state) {
            return capture
        }

        // 5. Create a build
        if let buildAction = considerCreatingBuild(player: player, state: state, playerIndex: playerIndex) {
            return buildAction
        }

        // 6. Discard
        return .discard(card: leastValuableCard(from: player.hand))
    }

    // MARK: - 1. Resolve active build

    private static func resolveBuild(build: Build, player: Player, state: GameState) -> PlayerAction {
        if let captureCard = player.hand.first(where: {
            !$0.isFaceCard && $0.captureValue == build.targetValue
        }) {
            let extra = matchingTableCards(value: build.targetValue, tableCards: state.tableCards)
            return .captureBuild(handCard: captureCard, buildID: build.id, additionalTableCards: extra)
        }

        // Try to extend with hand card alone (locks the build)
        if let extendCard = player.hand.first(where: { c in
            !c.isFaceCard && c.captureValue == build.targetValue &&
            player.hand.contains { other in
                other.id != c.id && !other.isFaceCard && other.captureValue == build.targetValue
            }
        }) {
            return .extendBuild(handCard: extendCard, tableCard: nil, buildID: build.id)
        }

        // Try to extend with hand card + table card
        if let (handCard, tableCard) = findExtensionPair(for: build, player: player, state: state) {
            return .extendBuild(handCard: handCard, tableCard: tableCard, buildID: build.id)
        }

        // Try to increase the build value
        if !build.isLocked {
            for handCard in player.hand where !handCard.isFaceCard {
                let newTarget = build.targetValue + handCard.captureValue
                guard newTarget <= 10 else { continue }
                let hasCapturing = player.hand.contains { c in
                    c.id != handCard.id && !c.isFaceCard && c.captureValue == newTarget
                }
                if hasCapturing {
                    return .increaseBuild(handCard: handCard, buildID: build.id, newTargetValue: newTarget)
                }
            }
        }

        return .discard(card: leastValuableCard(from: player.hand))
    }

    // MARK: - 2. Sweep

    private static func findSweep(player: Player, state: GameState) -> PlayerAction? {
        for handCard in player.hand {
            let groups = CaptureValidator.validCaptureGroups(
                card: handCard,
                tableCards: state.tableCards,
                builds: state.builds
            )
            if let combo = sweepCombination(groups: groups,
                                            allTableCards: state.tableCards,
                                            allBuilds: state.builds) {
                let tableCards = combo.flatMap { $0.cards }
                let builds = combo.compactMap { $0.build }
                return .capture(handCard: handCard, tableCards: tableCards, builds: builds)
            }
        }
        return nil
    }

    /// Finds a combination of groups that covers ALL table cards and builds (a sweep),
    /// using backtracking on the group list. Table size is small (≤4 cards) so this is fast.
    private static func sweepCombination(
        groups: [CaptureGroup],
        allTableCards: [Card],
        allBuilds: [Build]
    ) -> [CaptureGroup]? {
        guard !allTableCards.isEmpty || !allBuilds.isEmpty else { return nil }

        let allCardIDs  = Set(allTableCards.map { $0.id })
        let allBuildIDs = Set(allBuilds.map { $0.id })

        func backtrack(index: Int, selected: [CaptureGroup], usedIDs: Set<UUID>) -> [CaptureGroup]? {
            let coveredCards  = Set(selected.flatMap { $0.allCards.map { $0.id } })
            let coveredBuilds = Set(selected.compactMap { $0.build?.id })
            if coveredCards.isSuperset(of: allCardIDs) && coveredBuilds == allBuildIDs {
                return selected
            }
            guard index < groups.count else { return nil }
            let g = groups[index]
            let gIDs = Set(g.allCards.map { $0.id })
            if gIDs.isDisjoint(with: usedIDs) {
                if let result = backtrack(index: index + 1,
                                          selected: selected + [g],
                                          usedIDs: usedIDs.union(gIDs)) {
                    return result
                }
            }
            return backtrack(index: index + 1, selected: selected, usedIDs: usedIDs)
        }

        return backtrack(index: 0, selected: [], usedIDs: [])
    }

    // MARK: - 3. Steal opponent build

    private static func tryCaptureExistingBuild(
        build: Build, player: Player, state: GameState
    ) -> PlayerAction? {
        guard let captureCard = player.hand.first(where: {
            !$0.isFaceCard && $0.captureValue == build.targetValue
        }) else { return nil }
        let extra = matchingTableCards(value: build.targetValue, tableCards: state.tableCards)
        return .captureBuild(handCard: captureCard, buildID: build.id, additionalTableCards: extra)
    }

    // MARK: - 3b. Increase opponent's build

    private static func tryIncreaseOpponentBuild(
        build: Build, player: Player
    ) -> PlayerAction? {
        for handCard in player.hand where !handCard.isFaceCard {
            let newTarget = build.targetValue + handCard.captureValue
            guard newTarget <= 10 else { continue }
            let hasCapturing = player.hand.contains { c in
                c.id != handCard.id && !c.isFaceCard && c.captureValue == newTarget
            }
            if hasCapturing {
                return .increaseBuild(handCard: handCard, buildID: build.id, newTargetValue: newTarget)
            }
        }
        return nil
    }

    // MARK: - 4. Best regular capture

    private static func bestRegularCapture(player: Player, state: GameState) -> PlayerAction? {
        var best: (action: PlayerAction, score: Int)? = nil

        for handCard in player.hand {
            let groups = CaptureValidator.validCaptureGroups(
                card: handCard,
                tableCards: state.tableCards,
                builds: state.builds
            )
            guard !groups.isEmpty else { continue }

            // Face cards capture only one match at a time
            if handCard.isFaceCard {
                let picked = groups.max(by: { groupScore($0) < groupScore($1) })!
                let score = groupScore(picked)
                if score > (best?.score ?? -1) {
                    best = (.capture(handCard: handCard, tableCards: picked.cards, builds: []), score)
                }
                continue
            }

            let combo = greedyBestCombo(groups)
            let score = comboScore(combo)
            if score > (best?.score ?? -1) {
                let tableCards = combo.flatMap { $0.cards }
                let builds = combo.compactMap { $0.build }
                best = (.capture(handCard: handCard, tableCards: tableCards, builds: builds), score)
            }
        }
        return best?.action
    }

    /// Greedy non-overlapping group selection, sorted by value desc.
    private static func greedyBestCombo(_ groups: [CaptureGroup]) -> [CaptureGroup] {
        let sorted = groups.sorted { groupScore($0) > groupScore($1) }
        var selected: [CaptureGroup] = []
        var usedIDs = Set<UUID>()

        for group in sorted {
            let ids = Set(group.allCards.map { $0.id })
            if ids.isDisjoint(with: usedIDs) {
                selected.append(group)
                usedIDs.formUnion(ids)
            }
        }
        return selected
    }

    private static func groupScore(_ group: CaptureGroup) -> Int {
        var score = group.allCards.count
        for card in group.allCards {
            if card.isBigCasino    { score += 10 }
            if card.isLittleCasino { score += 5  }
            if card.isAce          { score += 3  }
            if card.isSpade        { score += 1  }
        }
        if group.isBuildGroup { score += 2 }
        return score
    }

    private static func comboScore(_ groups: [CaptureGroup]) -> Int {
        groups.reduce(0) { $0 + groupScore($1) }
    }

    // MARK: - 5. Build creation

    private static func considerCreatingBuild(player: Player, state: GameState, playerIndex: Int) -> PlayerAction? {
        guard !state.playerOwnsABuild(playerIndex) else { return nil }

        // Only build when table has enough cards to justify it
        guard state.tableCards.count >= 2 else { return nil }

        let hand = player.hand
        let tableCards = state.tableCards.filter { !$0.isFaceCard }

        var candidates: [(handCard: Card, tableCard: Card, target: Int, priority: Int)] = []

        for handCard in hand where !handCard.isFaceCard {
            for tableCard in tableCards {
                // Pair build: hand card value == table card value
                if handCard.captureValue == tableCard.captureValue {
                    let target = handCard.captureValue
                    let hasCapturing = hand.contains { c in
                        c.id != handCard.id && !c.isFaceCard && c.captureValue == target
                    }
                    if hasCapturing {
                        var priority = target + 4
                        if tableCard.isBigCasino    { priority += 5 }
                        if tableCard.isLittleCasino { priority += 3 }
                        if tableCard.isAce          { priority += 2 }
                        candidates.append((handCard, tableCard, target, priority))
                    }
                }

                // Sum build: hand + table = target
                let target = handCard.captureValue + tableCard.captureValue
                guard target <= 10 else { continue }

                let hasCapturing = hand.contains { c in
                    c.id != handCard.id && !c.isFaceCard && c.captureValue == target
                }
                guard hasCapturing else { continue }

                var priority = target
                if state.tableCards.contains(where: { $0.isBigCasino    }) { priority += 5 }
                if state.tableCards.contains(where: { $0.isLittleCasino }) { priority += 3 }
                if state.tableCards.contains(where: { $0.isAce          }) { priority += 2 }

                candidates.append((handCard, tableCard, target, priority))
            }
        }

        guard let best = candidates.max(by: { $0.priority < $1.priority }) else { return nil }
        return .build(handCard: best.handCard, tableCards: [best.tableCard], targetValue: best.target)
    }

    // MARK: - 6. Discard

    private static func leastValuableCard(from hand: [Card]) -> Card {
        hand.min(by: { discardPriority($0) < discardPriority($1) }) ?? hand[0]
    }

    /// Higher = more valuable = discard last
    private static func discardPriority(_ card: Card) -> Int {
        var p = card.captureValue
        if card.isBigCasino    { p += 20 }
        if card.isLittleCasino { p += 10 }
        if card.isAce          { p += 8  }
        if card.isSpade        { p += 2  }
        return p
    }

    // MARK: - Helpers

    private static func matchingTableCards(value: Int, tableCards: [Card]) -> [Card] {
        tableCards.filter { !$0.isFaceCard && $0.captureValue == value }
    }

    private static func findExtensionPair(
        for build: Build, player: Player, state: GameState
    ) -> (Card, Card)? {
        let hand = player.hand
        let table = state.tableCards.filter { !$0.isFaceCard }

        for handCard in hand where !handCard.isFaceCard {
            let needed = build.targetValue - handCard.captureValue
            guard needed > 0 else { continue }
            guard let tableCard = table.first(where: { $0.captureValue == needed }) else { continue }
            // Confirm still holds capturing card after spending handCard
            let hasCapturing = hand.contains { c in
                c.id != handCard.id && !c.isFaceCard && c.captureValue == build.targetValue
            }
            if hasCapturing { return (handCard, tableCard) }
        }
        return nil
    }
}
