import SwiftUI
import SpriteKit

// MARK: - Root navigation

struct RootView: View {
    @State private var showGame = false
    @State private var settings = GameSettings()

    var body: some View {
        if showGame {
            GameView(settings: settings, onExit: { showGame = false })
        } else {
            MenuView(settings: $settings, onStart: { showGame = true })
        }
    }
}

// MARK: - Menu

struct MenuView: View {
    @Binding var settings: GameSettings
    let onStart: () -> Void
    @State private var showingHowToPlay = false

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.40, blue: 0.15).ignoresSafeArea()

            GeometryReader { geo in
                let compact = geo.size.height < 500

                VStack(spacing: 0) {
                    Spacer(minLength: 10)

                    Text("Casino")
                        .font(.system(size: compact ? 36 : 48, weight: .heavy, design: .rounded))
                        .foregroundColor(.yellow)
                        .shadow(color: .black.opacity(0.4), radius: 4, x: 2, y: 2)

                    Text("A classic card game")
                        .font(.system(size: compact ? 14 : 16, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.8))
                        .padding(.top, 2)

                    Spacer(minLength: 10)

                    VStack(spacing: compact ? 14 : 20) {
                        // Game Mode
                        VStack(spacing: 8) {
                            Text("Game Mode")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.7))

                            Picker("Mode", selection: $settings.gameMode) {
                                ForEach(GameMode.allCases, id: \.self) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 280)
                        }

                        // Target Score
                        VStack(spacing: 8) {
                            Text("Play to \(settings.targetScore) points")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.7))

                            HStack {
                                Button("-5") {
                                    settings.targetScore = max(GameSettings.minimumTargetScore,
                                                               settings.targetScore - 5)
                                }
                                .buttonStyle(ChipButtonStyle())

                                Text("\(settings.targetScore)")
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .frame(minWidth: 50)

                                Button("+5") { settings.targetScore += 5 }
                                    .buttonStyle(ChipButtonStyle())
                            }
                        }
                    }

                    Spacer(minLength: 10)

                    Button("Deal") { onStart() }
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundColor(.black)
                        .frame(width: 160, height: 48)
                        .background(Color.yellow)
                        .clipShape(Capsule())
                        .shadow(radius: 4)
                        .padding(.bottom, 20)
                }
                .padding(.horizontal)
                .frame(width: geo.size.width, height: geo.size.height)
            }

            // Pull-down menu (top-left)
            VStack {
                HStack {
                    Menu {
                        Button("How to Play") { showingHowToPlay = true }
                        Picker("Variant", selection: $settings.variant) {
                            ForEach(GameVariant.allCases, id: \.self) { v in
                                Text(v.rawValue).tag(v)
                            }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.4))
                            .clipShape(Circle())
                    }
                    .padding()
                    Spacer()
                }
                Spacer()
            }

            if showingHowToPlay {
                HowToPlayView(onDismiss: { showingHowToPlay = false })
            }
        }
    }
}

// MARK: - Game container (SpriteKit scene hosted in SwiftUI)

struct GameView: View {
    let settings: GameSettings
    let onExit: () -> Void

    @StateObject private var engine: GameEngine
    @State private var showingReview = false
    @State private var showingHowToPlay = false

    init(settings: GameSettings, onExit: @escaping () -> Void) {
        self.settings = settings
        self.onExit = onExit
        _engine = StateObject(wrappedValue: GameEngine(settings: settings))
    }

    var body: some View {
        ZStack {
            SpriteView(scene: makeScene())
                .ignoresSafeArea()

            // Score overlay (shown between hands)
            if engine.state.phase == .handScoring {
                HandScoreView(
                    scores: engine.state.lastHandScores,
                    players: engine.state.players,
                    onContinue: { engine.startNextHand() }
                )
            }

            // Game over overlay
            if engine.state.phase == .gameOver {
                GameOverView(
                    players: engine.state.players,
                    onPlayAgain: {
                        engine.newGame(settings: settings)
                    },
                    onMenu: onExit
                )
            }

            // Pull-down menu (top-left)
            VStack {
                HStack {
                    Menu {
                        Button("How to Play") { showingHowToPlay = true }
                        Button("Review Round") { showingReview = true }
                        Divider()
                        Button("Main Menu") { onExit() }
                    } label: {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.4))
                            .clipShape(Circle())
                    }
                    .padding()
                    Spacer()
                }
                Spacer()
            }

            // Round review overlay
            if showingReview {
                RoundReviewView(
                    startBoard: engine.state.roundStartBoard,
                    startBuilds: engine.state.roundStartBuilds,
                    events: engine.state.roundEvents,
                    roundNumber: engine.state.roundNumber,
                    variant: engine.state.settings.variant,
                    onDismiss: { showingReview = false }
                )
            }

            // How to play overlay
            if showingHowToPlay {
                HowToPlayView(onDismiss: { showingHowToPlay = false })
            }

            // Action prompt overlay
            if !engine.pendingActionChoices.isEmpty {
                ActionPromptView(
                    choices: engine.pendingActionChoices,
                    onSelect: { choice in
                        engine.pendingActionChoices = []
                        engine.applyAction(choice.action)
                    },
                    onCancel: {
                        engine.pendingActionChoices = []
                    }
                )
            }
        }
        .onAppear { engine.newGame(settings: settings) }
    }

    private func makeScene() -> GameScene {
        let scene = GameScene()
        scene.engine = engine
        scene.scaleMode = .resizeFill
        return scene
    }
}

// MARK: - Hand Score View

struct HandScoreView: View {
    let scores: [HandScore]
    let players: [Player]
    let onContinue: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()

            VStack(spacing: 24) {
                Text("Hand Results")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)

                HStack(spacing: 40) {
                    ForEach(Array(zip(players, scores)), id: \.0.id) { player, score in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(player.name)
                                .font(.headline).foregroundColor(.white)
                            scoreRow("Most Cards",     value: score.mostCards)
                            scoreRow("Most Spades",    value: score.mostSpades)
                            scoreRow("Big Casino",     value: score.bigCasino)
                            scoreRow("Little Casino",  value: score.littleCasino)
                            scoreRow("Aces",           value: score.aces)
                            scoreRow("Sweeps",         value: score.sweeps)
                            Divider().background(Color.white)
                            scoreRow("Hand Total",     value: score.total, highlight: true)
                            scoreRow("Game Total",     value: player.totalScore, highlight: true)
                        }
                        .padding()
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(12)
                    }
                }

                Button("Next Hand") { onContinue() }
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.black)
                    .frame(width: 180, height: 50)
                    .background(Color.yellow)
                    .clipShape(Capsule())
            }
            .padding(40)
        }
    }

    private func scoreRow(_ label: String, value: Int, highlight: Bool = false) -> some View {
        HStack {
            Text(label).foregroundColor(.white.opacity(0.8))
            Spacer()
            Text("\(value)")
                .foregroundColor(highlight ? .yellow : .white)
                .fontWeight(highlight ? .bold : .regular)
        }
        .font(.system(size: 15, design: .rounded))
    }
}

// MARK: - Game Over View

struct GameOverView: View {
    let players: [Player]
    let onPlayAgain: () -> Void
    let onMenu: () -> Void

    private var winner: Player? {
        players.max(by: { $0.totalScore < $1.totalScore })
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()

            VStack(spacing: 28) {
                Text("Game Over")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)

                if let winner {
                    Text("\(winner.name) wins!")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }

                HStack(spacing: 24) {
                    ForEach(players) { player in
                        VStack {
                            Text(player.name).foregroundColor(.white).font(.headline)
                            Text("\(player.totalScore) pts")
                                .font(.system(size: 32, weight: .heavy, design: .rounded))
                                .foregroundColor(player.id == winner?.id ? .yellow : .white)
                        }
                        .padding()
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(12)
                    }
                }

                HStack(spacing: 20) {
                    Button("Play Again") { onPlayAgain() }
                        .buttonStyle(ChipButtonStyle(color: .yellow))
                    Button("Menu") { onMenu() }
                        .buttonStyle(ChipButtonStyle(color: .white.opacity(0.8)))
                }
            }
            .padding(40)
        }
    }
}

// MARK: - Action Prompt

struct ActionPromptView: View {
    let choices: [GameEngine.ActionChoice]
    let onSelect: (GameEngine.ActionChoice) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack {
            Spacer()

            VStack(spacing: 12) {
                Text("Choose Action")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)
                    .padding(.top, 4)

                ForEach(choices) { choice in
                    Button {
                        onSelect(choice)
                    } label: {
                        Text(choice.label)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: 320, minHeight: 40)
                            .background(Color.white.opacity(0.2))
                            .cornerRadius(8)
                    }
                }

                Button {
                    onCancel()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .frame(maxWidth: 320, minHeight: 40)
                        .background(Color.red.opacity(0.5))
                        .cornerRadius(8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(Color(red: 0.1, green: 0.1, blue: 0.1))
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - Round Review

struct RoundReviewView: View {
    let startBoard: [Card]
    let startBuilds: [Build]
    let events: [RoundEvent]
    let roundNumber: Int
    let variant: GameVariant
    let onDismiss: () -> Void

    private var recentEvents: [RoundEvent] {
        Array(events.suffix(4))
    }

    private var effectiveStartBoard: [Card] {
        if events.count > 4 {
            return events[events.count - 5].boardAfter
        }
        return startBoard
    }

    private var effectiveStartBuilds: [Build] {
        if events.count > 4 {
            return events[events.count - 5].buildsAfter
        }
        return startBuilds
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()

            VStack(spacing: 16) {
                Text(variant == .china ? "Recent Plays" : "Round \(roundNumber) Review")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Opening Board")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(0.7))

                        boardDisplay(cards: effectiveStartBoard, builds: effectiveStartBuilds)

                        Divider().background(Color.white.opacity(0.3))

                        if recentEvents.isEmpty {
                            Text("No actions yet this round.")
                                .font(.system(size: 18))
                                .foregroundColor(.white.opacity(0.5))
                                .italic()
                        } else {
                            ForEach(recentEvents) { event in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(event.description)
                                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                                        .foregroundColor(.white)

                                    boardDisplay(cards: event.boardAfter, builds: event.buildsAfter)
                                }
                                Divider().background(Color.white.opacity(0.15))
                            }
                        }
                    }
                    .padding(.horizontal)
                }

                Button("Close") { onDismiss() }
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.black)
                    .frame(width: 160, height: 48)
                    .background(Color.yellow)
                    .clipShape(Capsule())
            }
            .padding(.vertical, 30)
        }
    }

    private func boardDisplay(cards: [Card], builds: [Build]) -> some View {
        let items = cards.map { $0.displayName }
            + builds.map { "[\($0.isLocked ? "Locked " : "")Build \($0.targetValue)]" }
        let display = items.isEmpty ? "(empty)" : items.joined(separator: "  ")
        return Text(display)
            .font(.system(size: 18, design: .monospaced))
            .foregroundColor(.green)
    }
}

// MARK: - How to Play

struct HowToPlayView: View {
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.9).ignoresSafeArea()

            VStack(spacing: 12) {
                Text("How to Play Casino")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        section("Overview",
                            "Casino is a classic card game where players capture cards from the table by matching values. The goal is to score points by capturing specific cards and combinations. The game is played with a standard 52-card deck.")

                        section("Setup",
                            "Each hand begins with 4 cards dealt to each player and 4 cards placed face-up on the table. In Standard mode, players play all 4 cards before receiving the next batch (6 rounds per hand). In China mode, players draw 1 card at the start of each turn after their first play, keeping a hand of up to 4. The dealer alternates each hand, and the non-dealer always plays first.")

                        section("On Your Turn",
                            "Drag a card from your hand toward the table. You will be offered any legal actions available:")

                        bullet("Capture", "Play a card whose value matches a table card, or whose value equals the sum of two or more table cards. All captured cards go to your capture pile.")
                        bullet("Build", "Combine your card with one or more table cards to create a build (announced value). You must hold another card of that value to capture it on a later turn.")
                        bullet("Pair Build", "If your card matches a table card's value, you can pair them into a locked build, captured with a matching card on a later turn.")
                        bullet("Extend Build", "Add a new group of cards (from your hand and/or the table) to an existing build that equal the build's value. This locks the build.")
                        bullet("Increase Build", "Add a card from your hand to an unlocked build to raise its value. You must hold a card matching the new value. Either player may increase an opponent's unlocked build.")
                        bullet("Capture Build", "Play the matching card to capture a build and any table cards of the same value.")
                        bullet("Discard", "Place a card face-up on the table. You cannot discard if you own an active build.")

                        section("Face Cards",
                            "Jacks, Queens, and Kings can only be captured by pairing \u{2014} one matching face card captures one face card from the table. They cannot be used in builds.")

                        section("Builds",
                            "A build's value is the sum of its cards (for sum builds) or the shared value of its groups (for pair builds). A locked build (one with multiple groups) cannot have its value changed, but new groups of the same value may still be added. A player may only have one build at a time. If a table card matches the value of a new build, it is automatically added, locking the build.")

                        section("Sweeps",
                            "If you capture every card and build from the table in a single play, that's a sweep \u{2014} worth 1 bonus point.")

                        section("Scoring (per hand)", """
                            Most Cards (27+) \u{2014} 3 pts
                            Most Spades \u{2014} 1 pt
                            10\u{2666} Big Casino \u{2014} 2 pts
                            2\u{2660} Little Casino \u{2014} 1 pt
                            Each Ace captured \u{2014} 1 pt
                            Each Sweep \u{2014} 1 pt

                            If both players capture exactly 26 cards, no one scores Most Cards. The maximum possible per hand is 11 base points plus sweeps.
                            """)

                        section("Winning",
                            "Scores accumulate across hands. The first player to reach the target score (default 21) wins.")
                    }
                    .padding(.horizontal)
                }

                Button("Close") { onDismiss() }
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(.black)
                    .frame(width: 140, height: 44)
                    .background(Color.yellow)
                    .clipShape(Capsule())
            }
            .padding(.vertical, 30)
        }
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(.yellow.opacity(0.9))
            Text(body)
                .font(.system(size: 14, design: .rounded))
                .foregroundColor(.white.opacity(0.85))
        }
    }

    private func bullet(_ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("\u{2022}")
                .foregroundColor(.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text(body)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundColor(.white.opacity(0.8))
            }
        }
        .padding(.leading, 8)
    }
}

// MARK: - Shared button style

struct ChipButtonStyle: ButtonStyle {
    var color: Color = .white.opacity(0.8)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .bold, design: .rounded))
            .foregroundColor(.black)
            .frame(minWidth: 80, minHeight: 44)
            .padding(.horizontal, 16)
            .background(color)
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
