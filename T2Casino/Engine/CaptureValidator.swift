import Foundation

// MARK: - Capture Group

/// One valid capture unit: either a set of table cards (summing to the played card's value)
/// or a build whose targetValue matches. A full capture may combine multiple disjoint groups.
struct CaptureGroup: Identifiable {
    let id: UUID = UUID()
    var cards: [Card]      // table cards in this group (empty when the group IS a build)
    var build: Build?      // non-nil when this group represents a build

    var allCards: [Card] {
        guard let build else { return cards }
        return build.allCards + cards
    }

    // Convenience for display / scoring
    var isBuildGroup: Bool { build != nil }
}

// MARK: - CaptureValidator

struct CaptureValidator {

    /// Returns every individual capture group available when playing `card`.
    ///
    /// - For number cards: all non-empty subsets of non-face table cards summing to card.captureValue,
    ///   plus any builds whose targetValue equals card.captureValue.
    /// - For face cards: one group per matching-rank table card (pair-only; no builds).
    ///
    /// The UI presents these groups; the player selects which combination to execute.
    /// Call `isValidCombination(_:)` to validate a multi-group selection before applying.
    static func validCaptureGroups(
        card: Card,
        tableCards: [Card],
        builds: [Build]
    ) -> [CaptureGroup] {

        if card.isFaceCard {
            return tableCards
                .filter { $0.rank == card.rank }
                .map { CaptureGroup(cards: [$0], build: nil) }
        }

        let value = card.captureValue
        var groups: [CaptureGroup] = []

        // Matching builds
        for build in builds where build.targetValue == value {
            groups.append(CaptureGroup(cards: [], build: build))
        }

        // Subsets of non-face table cards summing to value
        let numberCards = tableCards.filter { !$0.isFaceCard }
        for subset in subsetsWithSum(cards: numberCards, target: value) {
            groups.append(CaptureGroup(cards: subset, build: nil))
        }

        return groups
    }

    /// Returns true when the selected groups form a legal combined capture:
    /// non-empty, all disjoint, no build or card used twice.
    static func isValidCombination(_ groups: [CaptureGroup]) -> Bool {
        guard !groups.isEmpty else { return false }
        var usedCardIDs  = Set<UUID>()
        var usedBuildIDs = Set<UUID>()

        for group in groups {
            if let build = group.build {
                guard !usedBuildIDs.contains(build.id) else { return false }
                usedBuildIDs.insert(build.id)
                for card in build.allCards {
                    guard !usedCardIDs.contains(card.id) else { return false }
                    usedCardIDs.insert(card.id)
                }
            }
            for card in group.cards {
                guard !usedCardIDs.contains(card.id) else { return false }
                usedCardIDs.insert(card.id)
            }
        }
        return true
    }

    /// Checks whether selecting ALL groups simultaneously would clear the entire table
    /// (a Sweep). Both tableCards and builds must be fully covered.
    static func isSweep(
        selectedGroups: [CaptureGroup],
        allTableCards: [Card],
        allBuilds: [Build]
    ) -> Bool {
        let capturedCardIDs = Set(selectedGroups.flatMap { $0.allCards.map { $0.id } })
        let capturedBuildIDs = Set(selectedGroups.compactMap { $0.build?.id })
        let allTableIDs = Set(allTableCards.map { $0.id })
        let allBuildIDs = Set(allBuilds.map { $0.id })
        return capturedCardIDs.isSuperset(of: allTableIDs) && capturedBuildIDs == allBuildIDs
    }

    // MARK: - Private: subset enumeration

    private static func subsetsWithSum(cards: [Card], target: Int) -> [[Card]] {
        var results: [[Card]] = []
        enumerate(cards: cards, target: target, index: 0, current: [], sum: 0, into: &results)
        return results
    }

    private static func enumerate(
        cards: [Card], target: Int,
        index: Int, current: [Card], sum: Int,
        into results: inout [[Card]]
    ) {
        if sum == target, !current.isEmpty {
            results.append(current)
            return  // all values positive — adding more would exceed target
        }
        guard sum < target, index < cards.count else { return }
        for i in index..<cards.count {
            enumerate(
                cards: cards, target: target,
                index: i + 1,
                current: current + [cards[i]],
                sum: sum + cards[i].captureValue,
                into: &results
            )
        }
    }
}
