import SpriteKit
import Combine

/// Main game scene. Owns the visual representation of the game table.
/// All rule logic lives in GameEngine; this scene only handles layout, animation, and input.
///
/// Layout (landscape):
///   Top strip    — opponent's hand (face down)
///   Center left  — opponent's captured pile (face down, count label)
///   Center       — table cards + any build
///   Center right — player's captured pile (face down, count label)
///   Bottom strip — player's hand (face up)
final class GameScene: SKScene {

    // MARK: - Properties

    var engine: GameEngine!
    private var cancellables = Set<AnyCancellable>()

    // Node layers
    private let tableLayer    = SKNode()
    private let handLayerBot  = SKNode()
    private let handLayerTop  = SKNode()
    private let pileLayerBot  = SKNode()
    private let pileLayerTop  = SKNode()
    private let buildLayer    = SKNode()
    private let uiLayer       = SKNode()

    // Live card nodes keyed by card ID
    private var tableCardNodes: [UUID: CardNode] = [:]
    private var handCardNodesBot: [UUID: CardNode] = [:]
    private var handCardNodesTop: [UUID: CardNode] = [:]

    // Drag state
    private var draggingNode: CardNode?
    private var dragOriginalPosition: CGPoint = .zero
    private var dragOriginalParent: SKNode?


    // MARK: - Geometry

    private var tableCenter: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
    private var handStripBot: CGFloat { frame.minY + 70 }
    private var handStripTop: CGFloat { frame.maxY - 70 }
    private var cardSpacing: CGFloat { 80 }

    // MARK: - Scene Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = UIColor(red: 0.05, green: 0.4, blue: 0.15, alpha: 1)

        [tableLayer, handLayerBot, handLayerTop,
         pileLayerBot, pileLayerTop, buildLayer, uiLayer].forEach { addChild($0) }

        setupPileLabels()
        subscribeToEngine()
    }

    // MARK: - Engine subscription

    private func subscribeToEngine() {
        engine.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.syncToState(self.engine.state)
            }
            .store(in: &cancellables)

        engine.lastRoundTriggered
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.showLastRoundBanner() }
            .store(in: &cancellables)

        engine.forfeitOccurred
            .receive(on: RunLoop.main)
            .sink { [weak self] loserIdx in self?.showForfeitAlert(loserIndex: loserIdx) }
            .store(in: &cancellables)

        engine.actionApplied
            .receive(on: RunLoop.main)
            .sink { [weak self] action in
                guard let self else { return }
                let aiIndex = self.engine.state.players.firstIndex { $0.type == .ai } ?? -1
                let actorIndex = self.engine.state.opponentIndex
                guard actorIndex == aiIndex else { return }
                if let message = self.describeAction(action, playerName: self.engine.state.players[actorIndex].name) {
                    self.showActionBanner(message)
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - State sync (called after every engine update)

    private func syncToState(_ state: GameState) {
        rebuildTableCards(state.tableCards)
        rebuildBuilds(state.builds)
        rebuildHand(state.players[0].hand, layer: handLayerBot, faceUp: true, y: handStripBot)
        rebuildHand(state.players[1].hand, layer: handLayerTop, faceUp: false, y: handStripTop)
        updatePileLabels(state)
        updateTurnIndicator(state)

        if state.phase == .playing && state.currentPlayer.type == .ai {
            triggerAITurn()
        }
    }

    // MARK: - Layout builders

    private func rebuildTableCards(_ cards: [Card]) {
        let currentIDs = Set(cards.map { $0.id })
        for (id, node) in tableCardNodes where !currentIDs.contains(id) {
            node.removeFromParent()
            tableCardNodes[id] = nil
        }
        let total = cards.count
        for (i, card) in cards.enumerated() {
            let node = tableCardNodes[card.id] ?? makeTableCardNode(card)
            let x = tableCenter.x + CGFloat(i - total / 2) * cardSpacing + (total.isMultiple(of: 2) ? cardSpacing / 2 : 0)
            node.position = CGPoint(x: x, y: tableCenter.y)
            tableCardNodes[card.id] = node
        }
    }

    private var buildValueLabels: [SKLabelNode] = []

    private func rebuildBuilds(_ builds: [Build]) {
        buildLayer.removeAllChildren()
        buildValueLabels.forEach { $0.removeFromParent() }
        buildValueLabels = []

        guard !builds.isEmpty else { return }

        let tableCount = engine.state.tableCards.count
        var nextBuildX: CGFloat
        if tableCount > 0 {
            let lastTableX = tableCenter.x + CGFloat(tableCount - 1 - tableCount / 2) * cardSpacing
                + (tableCount.isMultiple(of: 2) ? cardSpacing / 2 : 0)
            nextBuildX = lastTableX + cardSpacing
        } else {
            nextBuildX = tableCenter.x
        }

        for build in builds {
            let allCards = build.allCards
            for (i, card) in allCards.enumerated() {
                let node = CardNode(card: card, faceUp: true)
                let offset = CGFloat(i) * 12 - CGFloat(allCards.count - 1) * 6
                node.position = CGPoint(x: nextBuildX + offset, y: tableCenter.y)
                buildLayer.addChild(node)
            }

            let lockText = build.isLocked ? " locked" : ""
            let label = SKLabelNode(text: "Build \(build.targetValue)\(lockText)")
            label.fontName = "AvenirNext-Bold"
            label.fontSize = 18
            label.fontColor = .yellow
            label.position = CGPoint(x: nextBuildX, y: tableCenter.y + 60)
            uiLayer.addChild(label)
            buildValueLabels.append(label)

            nextBuildX += cardSpacing
        }
    }

    private func rebuildHand(_ cards: [Card], layer: SKNode, faceUp: Bool, y: CGFloat) {
        layer.removeAllChildren()
        let total = cards.count
        for (i, card) in cards.enumerated() {
            let node = CardNode(card: card, faceUp: faceUp)
            let x = frame.midX + CGFloat(i - total / 2) * cardSpacing + (total.isMultiple(of: 2) ? cardSpacing / 2 : 0)
            node.position = CGPoint(x: x, y: y)
            layer.addChild(node)
        }
        if faceUp {
            handCardNodesBot = Dictionary(uniqueKeysWithValues: cards.enumerated().compactMap { (_, card) in
                (layer.children.compactMap { $0 as? CardNode }.first { $0.card.id == card.id }).map { (card.id, $0) }
            })
        }
    }

    private func makeTableCardNode(_ card: Card) -> CardNode {
        let node = CardNode(card: card, faceUp: true)
        tableLayer.addChild(node)
        return node
    }

    // MARK: - UI Elements

    private let botCaptureLabel = SKLabelNode()
    private let topCaptureLabel = SKLabelNode()

    private func setupPileLabels() {
        for label in [botCaptureLabel, topCaptureLabel] {
            label.fontName = "AvenirNext-Medium"
            label.fontSize = 16
            label.fontColor = .white
            uiLayer.addChild(label)
        }
        botCaptureLabel.position = CGPoint(x: frame.maxX - 60, y: handStripBot + 30)
        topCaptureLabel.position = CGPoint(x: frame.maxX - 60, y: handStripTop - 30)
    }

    private func updatePileLabels(_ state: GameState) {
        botCaptureLabel.text = "Captured: \(state.players[0].capturedCards.count)"
        topCaptureLabel.text = "Captured: \(state.players[1].capturedCards.count)"
    }

    private func updateTurnIndicator(_ state: GameState) {}

    // MARK: - Touch / Drag Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let loc = touch.location(in: self)

        // Handle last-round banner tap
        if engine.state.phase == .awaitingLastRound {
            if let banner = uiLayer.childNode(withName: "lastRoundBanner") {
                banner.removeFromParent()
            }
            engine.acknowledgeLastRound()
            return
        }

        // Dismiss AI action banner
        if let banner = uiLayer.childNode(withName: "actionBanner") {
            banner.removeFromParent()
            return
        }

        // Block touches while action prompt is showing
        guard engine.pendingActionChoices.isEmpty else { return }

        guard engine.state.phase == .playing else { return }
        guard engine.state.currentPlayer.type == .human else { return }

        if let node = nodes(at: loc).compactMap({ $0 as? CardNode }).first,
           isInBottomHand(node) {
            beginDrag(node: node, at: loc)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let dragging = draggingNode else { return }
        dragging.position = touch.location(in: self)
        highlightDropTargets(at: dragging.position, for: dragging.card)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let dragging = draggingNode else { return }
        let dropPoint = touch.location(in: self)
        handleDrop(of: dragging, at: dropPoint)
        clearHighlights()
        draggingNode = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        returnDraggingCardToOrigin()
        clearHighlights()
        draggingNode = nil
    }

    // MARK: - Drag helpers

    private func beginDrag(node: CardNode, at point: CGPoint) {
        draggingNode = node
        dragOriginalPosition = node.position
        dragOriginalParent = node.parent
        node.zPosition = 100
        node.run(SKAction.scale(to: 1.1, duration: 0.1))
    }

    private func highlightDropTargets(at point: CGPoint, for card: Card) {
        let groups = engine.validCaptureGroups(for: card)
        let captureTargetIDs = Set(groups.flatMap { $0.allCards.map { $0.id } })

        for (id, node) in tableCardNodes {
            node.isHighlighted = captureTargetIDs.contains(id)
        }
    }

    private func clearHighlights() {
        tableCardNodes.values.forEach { $0.isHighlighted = false }
    }

    private func handleDrop(of dragging: CardNode, at point: CGPoint) {
        let handCard = dragging.card

        // Detect which table card the player dropped on (if any)
        let dropTargetCard = tableCardNodes.first { (_, node) in
            node.frame.contains(point)
        }?.value.card

        // Face card with a match on the table: capture one matching card
        if handCard.isFaceCard {
            let groups = engine.validCaptureGroups(for: handCard)
            if !groups.isEmpty {
                returnDraggingCardToOrigin()
                let picked: CaptureGroup
                if let target = dropTargetCard,
                   let match = groups.first(where: { $0.cards.contains { $0.id == target.id } }) {
                    picked = match
                } else {
                    picked = groups[0]
                }
                engine.applyAction(.capture(handCard: handCard, tableCards: picked.cards, builds: []))
                return
            }
        }

        var choices: [GameEngine.ActionChoice] = []

        // Check capture options — find all maximal non-overlapping group combos
        let groups = engine.validCaptureGroups(for: handCard)
        if !groups.isEmpty {
            var combos = maximalCaptureCombinations(groups: groups)

            // If dropped on a specific table card, prefer combos containing it
            if let target = dropTargetCard {
                let filtered = combos.filter { combo in
                    combo.flatMap { $0.cards }.contains { $0.id == target.id }
                }
                if !filtered.isEmpty { combos = filtered }
            }

            for combo in combos {
                let tableCards = combo.flatMap { $0.cards }
                let builds = combo.compactMap { $0.build }
                let capturedNames = (tableCards.map { $0.displayName } + builds.map { "Build \($0.targetValue)" }).joined(separator: ", ")
                choices.append(GameEngine.ActionChoice(
                    label: "Capture \(capturedNames)",
                    action: .capture(handCard: handCard, tableCards: tableCards, builds: builds)
                ))
            }
        }

        // Check build options (new build)
        let buildOptions = validBuildOptions(for: handCard)
        for option in buildOptions {
            let cardNames = option.tableCards.map { $0.displayName }.joined(separator: "+")
            choices.append(GameEngine.ActionChoice(
                label: "Build \(option.targetValue) (\(handCard.displayName)+\(cardNames))",
                action: .build(handCard: handCard, tableCards: option.tableCards, targetValue: option.targetValue)
            ))
        }

        // Check extend build options (add group to existing build)
        let extendOptions = validExtendOptions(for: handCard)
        for option in extendOptions {
            if let tc = option.tableCard {
                choices.append(GameEngine.ActionChoice(
                    label: "Add to Build \(option.targetValue) (\(handCard.displayName)+\(tc.displayName))",
                    action: .extendBuild(handCard: handCard, tableCard: tc, buildID: option.buildID)
                ))
            } else {
                choices.append(GameEngine.ActionChoice(
                    label: "Add \(handCard.displayName) to Build \(option.targetValue)",
                    action: .extendBuild(handCard: handCard, tableCard: nil, buildID: option.buildID)
                ))
            }
        }

        // Check increase build options
        let increaseOptions = validIncreaseOptions(for: handCard)
        for option in increaseOptions {
            choices.append(GameEngine.ActionChoice(
                label: "Increase Build to \(option.newTarget)",
                action: .increaseBuild(handCard: handCard, buildID: option.buildID, newTargetValue: option.newTarget)
            ))
        }

        // Check discard
        if engine.canDiscard(playerIndex: engine.state.currentPlayerIndex) {
            choices.append(GameEngine.ActionChoice(
                label: "Discard \(handCard.displayName)",
                action: .discard(card: handCard)
            ))
        }

        if choices.isEmpty {
            dragging.shake()
            returnDraggingCardToOrigin()
            return
        }

        returnDraggingCardToOrigin()

        if choices.count == 1 {
            engine.applyAction(choices[0].action)
            return
        }

        // Multiple options — show SwiftUI prompt
        engine.pendingActionChoices = choices
    }

    private func returnDraggingCardToOrigin() {
        guard let node = draggingNode else { return }
        node.run(SKAction.group([
            SKAction.move(to: dragOriginalPosition, duration: 0.2),
            SKAction.scale(to: 1.0, duration: 0.1)
        ]))
        node.zPosition = 0
    }

    // MARK: - Build Option Computation

    private struct BuildOption {
        let tableCards: [Card]
        let targetValue: Int
    }

    private func validBuildOptions(for handCard: Card) -> [BuildOption] {
        guard !handCard.isFaceCard else { return [] }
        let playerIdx = engine.state.currentPlayerIndex
        guard !engine.state.playerOwnsABuild(playerIdx) else { return [] }
        let playerHand = engine.state.players[playerIdx].hand
        let numberTableCards = engine.state.tableCards.filter { !$0.isFaceCard }

        var options: [BuildOption] = []
        var seenKeys = Set<String>()

        // Pair build: hand card value matches a table card value
        for tableCard in numberTableCards where tableCard.captureValue == handCard.captureValue {
            let target = handCard.captureValue
            let key = "pair-\(target)"
            guard !seenKeys.contains(key) else { continue }
            let hasCapturing = playerHand.contains { c in
                c.id != handCard.id && !c.isFaceCard && c.captureValue == target
            }
            if hasCapturing {
                seenKeys.insert(key)
                options.append(BuildOption(tableCards: [tableCard], targetValue: target))
            }
        }

        // Sum builds: hand card + table card(s) = target
        for tableCard in numberTableCards {
            let target = handCard.captureValue + tableCard.captureValue
            let key = "sum-\(target)"
            guard target <= 10 else { continue }
            guard !seenKeys.contains(key) else { continue }

            let hasCapturing = playerHand.contains { c in
                c.id != handCard.id && !c.isFaceCard && c.captureValue == target
            }
            if hasCapturing {
                seenKeys.insert(key)
                options.append(BuildOption(tableCards: [tableCard], targetValue: target))
            }
        }

        for i in 0..<numberTableCards.count {
            for j in (i+1)..<numberTableCards.count {
                let target = handCard.captureValue + numberTableCards[i].captureValue + numberTableCards[j].captureValue
                let key = "sum-\(target)"
                guard target <= 10 else { continue }
                guard !seenKeys.contains(key) else { continue }

                let hasCapturing = playerHand.contains { c in
                    c.id != handCard.id && !c.isFaceCard && c.captureValue == target
                }
                if hasCapturing {
                    seenKeys.insert(key)
                    options.append(BuildOption(tableCards: [numberTableCards[i], numberTableCards[j]], targetValue: target))
                }
            }
        }

        return options
    }

    // MARK: - Extend Build Options

    private struct ExtendOption {
        let buildID: UUID
        let targetValue: Int
        let tableCard: Card?
    }

    private func validExtendOptions(for handCard: Card) -> [ExtendOption] {
        guard !handCard.isFaceCard else { return [] }
        let playerIdx = engine.state.currentPlayerIndex
        let playerHand = engine.state.players[playerIdx].hand

        var options: [ExtendOption] = []

        for build in engine.state.builds {
            let hasCapturing = playerHand.contains { c in
                c.id != handCard.id && !c.isFaceCard && c.captureValue == build.targetValue
            }
            guard hasCapturing else { continue }

            // Hand card alone matches build value
            if handCard.captureValue == build.targetValue {
                options.append(ExtendOption(buildID: build.id, targetValue: build.targetValue, tableCard: nil))
            }

            // Hand card + a table card matches build value
            let needed = build.targetValue - handCard.captureValue
            if needed > 0 {
                for tableCard in engine.state.tableCards where !tableCard.isFaceCard {
                    if tableCard.captureValue == needed {
                        options.append(ExtendOption(buildID: build.id, targetValue: build.targetValue, tableCard: tableCard))
                        break
                    }
                }
            }
        }

        return options
    }

    // MARK: - Increase Build Options

    private struct IncreaseOption {
        let buildID: UUID
        let newTarget: Int
    }

    private func validIncreaseOptions(for handCard: Card) -> [IncreaseOption] {
        guard !handCard.isFaceCard else { return [] }
        let playerIdx = engine.state.currentPlayerIndex
        let playerHand = engine.state.players[playerIdx].hand

        var options: [IncreaseOption] = []

        for build in engine.state.builds where !build.isLocked {
            let newTarget = build.targetValue + handCard.captureValue
            guard newTarget <= 10 else { continue }

            let hasCapturing = playerHand.contains { c in
                c.id != handCard.id && !c.isFaceCard && c.captureValue == newTarget
            }
            if hasCapturing {
                options.append(IncreaseOption(buildID: build.id, newTarget: newTarget))
            }
        }

        return options
    }

    // MARK: - Banners & Alerts

    private func describeAction(_ action: PlayerAction, playerName: String) -> String? {
        GameEngine.describeAction(action, playerName: playerName)
    }

    private func showActionBanner(_ text: String) {
        uiLayer.childNode(withName: "actionBanner")?.removeFromParent()

        let banner = SKSpriteNode(color: UIColor(white: 0.45, alpha: 1),
                                  size: CGSize(width: 420, height: 100))
        banner.position = CGPoint(x: frame.midX, y: frame.midY + 60)
        banner.zPosition = 200
        banner.name = "actionBanner"

        let label = SKLabelNode(text: text)
        label.fontName = "AvenirNext-Bold"
        label.fontSize = 20
        label.fontColor = .white
        label.verticalAlignmentMode = .center
        label.preferredMaxLayoutWidth = 380
        label.numberOfLines = 2
        banner.addChild(label)

        let sub = SKLabelNode(text: "Tap to continue")
        sub.fontName = "AvenirNext-Regular"
        sub.fontSize = 16
        sub.fontColor = .white.withAlphaComponent(0.7)
        sub.position = CGPoint(x: 0, y: -30)
        banner.addChild(sub)

        uiLayer.addChild(banner)
    }

    private func showLastRoundBanner() {
        let banner = SKSpriteNode(color: UIColor.black.withAlphaComponent(0.8),
                                  size: CGSize(width: 420, height: 100))
        banner.position = CGPoint(x: frame.midX, y: frame.midY + 60)
        banner.zPosition = 200

        let label = SKLabelNode(text: "LAST ROUND")
        label.fontName = "AvenirNext-Heavy"
        label.fontSize = 36
        label.fontColor = .yellow
        label.verticalAlignmentMode = .center
        banner.addChild(label)

        let sub = SKLabelNode(text: "Tap to continue")
        sub.fontName = "AvenirNext-Regular"
        sub.fontSize = 16
        sub.fontColor = .white
        sub.position = CGPoint(x: 0, y: -30)
        banner.addChild(sub)

        uiLayer.addChild(banner)
        banner.name = "lastRoundBanner"
    }

    private func showForfeitAlert(loserIndex: Int) {
        let loserName = engine.state.players[loserIndex].name
        print("FORFEIT: \(loserName) cheated or could not resolve their build.")
    }

    // MARK: - AI Turn

    private var aiTurnInProgress = false

    private func triggerAITurn() {
        guard engine.state.phase == .playing else { return }
        guard engine.state.currentPlayer.type == .ai else { return }
        guard !aiTurnInProgress else { return }

        aiTurnInProgress = true
        let delay = SKAction.wait(forDuration: 0.8)
        run(delay) { [weak self] in
            guard let self else { return }
            self.aiTurnInProgress = false
            guard self.engine.state.phase == .playing,
                  self.engine.state.currentPlayer.type == .ai else { return }
            let action = AIPlayer.chooseAction(
                state: self.engine.state,
                playerIndex: self.engine.state.currentPlayerIndex
            )
            self.engine.applyAction(action)
            self.syncToState(self.engine.state)
        }
    }

    // MARK: - Capture Combination Logic

    private func maximalCaptureCombinations(groups: [CaptureGroup]) -> [[CaptureGroup]] {
        var allValid: [[CaptureGroup]] = []

        func enumerate(index: Int, selected: [CaptureGroup], usedIDs: Set<UUID>) {
            if index == groups.count {
                if !selected.isEmpty { allValid.append(selected) }
                return
            }
            let g = groups[index]
            let gIDs = Set(g.allCards.map { $0.id })
            if gIDs.isDisjoint(with: usedIDs) {
                enumerate(index: index + 1, selected: selected + [g], usedIDs: usedIDs.union(gIDs))
            }
            enumerate(index: index + 1, selected: selected, usedIDs: usedIDs)
        }

        enumerate(index: 0, selected: [], usedIDs: [])

        return allValid.filter { combo in
            let usedIDs = Set(combo.flatMap { $0.allCards.map { $0.id } })
            let selectedIDs = Set(combo.map { $0.id })
            let canAddMore = groups.contains { g in
                !selectedIDs.contains(g.id) &&
                Set(g.allCards.map { $0.id }).isDisjoint(with: usedIDs)
            }
            return !canAddMore
        }
    }

    // MARK: - Helpers

    private func isInBottomHand(_ node: CardNode) -> Bool {
        handCardNodesBot[node.card.id] != nil
    }
}
