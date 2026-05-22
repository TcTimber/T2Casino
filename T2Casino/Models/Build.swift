import Foundation

/// A Build is a set of card groups on the table, all summing to the same target value,
/// announced by the player who created it. The owner must hold a card equal to targetValue
/// to capture it on a future turn.
///
/// A build becomes "locked" once more than one group is stacked on it, preventing
/// its value from being altered (though additional groups of the same value may still be added).
struct Build: Identifiable, Codable {
    let id: UUID

    /// Each inner array is one group of cards whose captureValues sum to targetValue.
    /// A newly created build has one group: [handCard] + selectedTableCards.
    var cardGroups: [[Card]]

    /// The announced value of this build (all groups sum to this).
    var targetValue: Int

    /// The player ID who created or last modified this build.
    /// Only this player's opponent may steal it; the owner must capture or extend it.
    var ownerID: UUID

    /// True once a second group has been added. A locked build cannot have its value
    /// increased, but additional groups summing to the same value may still be appended.
    var isLocked: Bool

    init(cardGroups: [[Card]], targetValue: Int, ownerID: UUID) {
        self.id = UUID()
        self.cardGroups = cardGroups
        self.targetValue = targetValue
        self.ownerID = ownerID
        self.isLocked = cardGroups.count > 1
    }

    var allCards: [Card] { cardGroups.flatMap { $0 } }

    /// Add another group of cards (locks the build).
    mutating func addGroup(_ group: [Card]) {
        cardGroups.append(group)
        isLocked = true
    }

    /// Increase the build value by adding a hand card on top (only valid when not locked).
    /// The caller must validate that the player holds the new capturing card.
    mutating func increaseValue(addingCard card: Card, newTargetValue: Int) {
        // Flatten all existing cards into one group alongside the new card
        let merged = allCards + [card]
        cardGroups = [merged]
        targetValue = newTargetValue
        // isLocked remains false — this is still a single-group build at the new value
    }
}
