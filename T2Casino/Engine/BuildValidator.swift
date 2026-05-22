import Foundation

// MARK: - Result type

enum BuildValidationResult {
    case valid
    case invalid(String)   // human-readable reason

    var isValid: Bool {
        if case .valid = self { return true }
        return false
    }
    var errorMessage: String? {
        if case .invalid(let msg) = self { return msg }
        return nil
    }
}

// MARK: - BuildValidator

struct BuildValidator {

    // MARK: Create a new build

    /// Validates that a player may create a new build:
    ///   handCard + tableCards must sum to targetValue,
    ///   no build already exists on the table,
    ///   no face cards involved,
    ///   and the player MUST hold a separate card equal to targetValue in their hand.
    ///   Failing the last check is treated as cheating (→ forfeit).
    static func canCreateBuild(
        handCard: Card,
        tableCards: [Card],
        targetValue: Int,
        playerHand: [Card],
        existingBuilds: [Build],
        playerID: UUID
    ) -> BuildValidationResult {

        if handCard.isFaceCard {
            return .invalid("Face cards cannot be used in builds.")
        }
        for card in tableCards where card.isFaceCard {
            return .invalid("Face cards cannot be included in a build.")
        }
        if existingBuilds.contains(where: { $0.ownerID == playerID }) {
            return .invalid("You already have a build on the table.")
        }

        let sum = handCard.captureValue + tableCards.reduce(0) { $0 + $1.captureValue }
        let isPairBuild = handCard.captureValue == targetValue &&
                          tableCards.allSatisfy { $0.captureValue == targetValue }
        if sum != targetValue && !isPairBuild {
            return .invalid("The selected cards sum to \(sum), not \(targetValue).")
        }

        // The player must hold the capturing card (a different card equal to targetValue)
        let hasCapturingCard = playerHand.contains { card in
            card.id != handCard.id && !card.isFaceCard && card.captureValue == targetValue
        }
        if !hasCapturingCard {
            return .invalid("CHEAT: You must hold a \(targetValue) in your hand to create this build.")
        }

        return .valid
    }

    // MARK: Extend an existing build (add a new group, same value → locks it)

    static func canExtendBuild(
        build: Build,
        handCard: Card,
        tableCard: Card?,
        playerHand: [Card]
    ) -> BuildValidationResult {

        if handCard.isFaceCard {
            return .invalid("Face cards cannot be used in builds.")
        }
        if let tc = tableCard, tc.isFaceCard {
            return .invalid("Face cards cannot be used in builds.")
        }

        let sum = handCard.captureValue + (tableCard?.captureValue ?? 0)
        if sum != build.targetValue {
            return .invalid("The cards sum to \(sum), not the build value of \(build.targetValue).")
        }

        let hasCapturingCard = playerHand.contains { card in
            card.id != handCard.id && !card.isFaceCard && card.captureValue == build.targetValue
        }
        if !hasCapturingCard {
            return .invalid("CHEAT: You must hold a \(build.targetValue) to extend this build.")
        }

        return .valid
    }

    // MARK: Increase a build's value (add a card, announce new higher value)

    /// The new value is: existing targetValue + handCard.captureValue.
    /// The build must not be locked. The player must hold the new capturing card.
    static func canIncreaseBuild(
        build: Build,
        handCard: Card,
        playerHand: [Card]
    ) -> BuildValidationResult {

        if build.isLocked {
            return .invalid("Locked builds cannot have their value increased.")
        }
        if handCard.isFaceCard {
            return .invalid("Face cards cannot be added to a build.")
        }

        let newTargetValue = build.targetValue + handCard.captureValue
        if newTargetValue > 10 {
            return .invalid("Build value cannot exceed 10.")
        }

        let hasCapturingCard = playerHand.contains { card in
            card.id != handCard.id && !card.isFaceCard && card.captureValue == newTargetValue
        }
        if !hasCapturingCard {
            return .invalid("CHEAT: You must hold a \(newTargetValue) to increase this build.")
        }

        return .valid
    }

    // MARK: Capture a build

    /// A player captures a build by playing the card that matches its targetValue.
    /// They may simultaneously capture additional table cards of the same value.
    static func canCaptureBuild(
        build: Build,
        handCard: Card,
        additionalTableCards: [Card]
    ) -> BuildValidationResult {

        if handCard.isFaceCard || handCard.captureValue != build.targetValue {
            return .invalid("You need a \(build.targetValue) to capture this build.")
        }

        for card in additionalTableCards where card.isFaceCard {
            return .invalid("Additional capture cards must be number cards.")
        }

        return .valid
    }
}
