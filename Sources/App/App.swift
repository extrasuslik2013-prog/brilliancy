import SwiftUI

@main struct BrilliancyApp: App {
    @State private var game = Game()
    var body: some Scene {
        WindowGroup {
            ContentView(game: game)
                .preferredColorScheme(.dark)
                // The phone sits next to a real board, so it should not go to sleep.
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        }
    }
}

struct ContentView: View {
    @Bindable var game: Game
    @AppStorage("flipped") private var flipped = false
    @AppStorage("hint") private var hint = false
    @State private var summary = ProcessInfo.processInfo.arguments.contains("-summary")
    @State private var confirmNew = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                evalBar
                BoardView(game: game, flipped: flipped, showHint: hint)
                    .frame(maxWidth: 640)
                    .layoutPriority(1)
                coach.padding(.horizontal, 12)
                moveList
                controls.padding(.horizontal, 12)
            }
            .padding(.bottom, 6)
            .background(Color(red: 0.13, green: 0.125, blue: 0.115).ignoresSafeArea())
            .navigationTitle("Brilliancy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("New", systemImage: "plus") { confirmNew = true }.disabled(game.moves.isEmpty)
                        .confirmationDialog("Start a new game?", isPresented: $confirmNew, titleVisibility: .visible) {
                            Button("Clear the board", role: .destructive) { withAnimation { game.reset() } }
                        }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Summary", systemImage: "chart.bar.xaxis") { summary = true }.disabled(game.moves.isEmpty)
                    Menu("Options", systemImage: "ellipsis") {
                        Picker("Analysis", selection: $game.speed) {
                            ForEach(Speed.allCases) { Text($0.title).tag($0) }
                        }
                        Button("Rate the game again", systemImage: "arrow.clockwise") { game.rerate() }.disabled(game.moves.isEmpty)
                    }
                }
            }
            .sheet(isPresented: $summary) { SummaryView(game: game).presentationDetents([.medium, .large]) }
        }
    }

    private var evalBar: some View {
        let win = game.whiteWin ?? 0.5
        return GeometryReader { g in
            ZStack(alignment: win >= 0.5 ? .leading : .trailing) {
                Color(white: 0.27)
                HStack(spacing: 0) { Color(white: 0.95).frame(width: g.size.width * win); Spacer(minLength: 0) }
                Text(evalText).font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(win >= 0.5 ? Color.black : .white).padding(.horizontal, 8)
            }
        }
        .frame(height: 22)
        .animation(.smooth, value: win)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Evaluation \(evalText)")
    }

    private var evalText: String {
        if let e = game.position.ending { return e == .checkmate ? (game.position.whiteToMove ? "0-1" : "1-0") : "½-½" }
        guard let s = game.whiteScore else { return "" }
        if let m = s.mate { return "\(m < 0 ? "-" : "")M\(abs(m))" }
        return String(format: "%+.1f", Double(s.cp) / 100)
    }

    private var coach: some View {
        HStack(spacing: 12) {
            if game.engineFailed {
                Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(.orange)
                text("Engine did not start", "Moves can't be rated. Reinstall the app to fix it.")
            } else if game.cursor == 0 {
                text("Play a move", "Move for both sides. Every move gets a rating.")
            } else if let r = game.lastReview {
                Badge(rating: r.rating, size: 38)
                text("\(game.sans[game.cursor - 1])  \(r.rating.title)", r.detail, tint: r.rating.color)
            } else {
                ProgressView().frame(width: 38)
                text(game.sans[game.cursor - 1], "Rating this move")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 66)
        .background(Color(white: 1, opacity: 0.07), in: RoundedRectangle(cornerRadius: 14))
    }

    private func text(_ title: String, _ detail: String, tint: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline).foregroundStyle(tint).brightness(0.12)
            if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75) }
        }
    }

    private var moveList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(stride(from: 0, to: game.moves.count, by: 2)), id: \.self) { i in
                        HStack(spacing: 6) {
                            Text("\(i / 2 + 1).").foregroundStyle(.secondary).monospacedDigit().frame(width: 34, alignment: .trailing)
                            moveButton(i)
                            if i + 1 < game.moves.count { moveButton(i + 1) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                        }
                        .id(i / 2)
                    }
                }
                .padding(.horizontal, 12)
            }
            .task(id: game.cursor) {
                // A row added by this move has to be laid out before it can be scrolled to.
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                withAnimation { proxy.scrollTo(max(0, game.cursor - 1) / 2, anchor: .bottom) }
            }
        }
        .frame(minHeight: 80, maxHeight: .infinity)
    }

    private func moveButton(_ i: Int) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { game.cursor = i + 1 } } label: {
            HStack(spacing: 7) {
                if let r = game.reviews[i] { Badge(rating: r.rating, size: 20) } else { Circle().fill(.white.opacity(0.12)).frame(width: 20, height: 20) }
                Text(game.sans[i]).fontWeight(.semibold).foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 34)
            .background(game.cursor == i + 1 ? Color.white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var controls: some View {
        HStack {
            control("Flip", "arrow.up.arrow.down") { withAnimation { flipped.toggle() } }
            control("Hint", hint ? "lightbulb.fill" : "lightbulb", tint: hint ? .yellow : .white) { hint.toggle() }
            control("Undo", "arrow.uturn.backward") { withAnimation(.snappy(duration: 0.2)) { game.undo() } }.disabled(game.cursor == 0)
            control("Back", "chevron.left") { withAnimation(.snappy(duration: 0.2)) { game.cursor -= 1 } }.disabled(game.cursor == 0)
            control("Next", "chevron.right") { withAnimation(.snappy(duration: 0.2)) { game.cursor += 1 } }.disabled(game.cursor == game.moves.count)
        }
    }

    private func control(_ title: String, _ icon: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).frame(height: 24)
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .tint(tint)
    }
}

struct SummaryView: View {
    let game: Game

    private func side(_ white: Bool) -> [Review] {
        game.reviews.enumerated().compactMap { ($0 % 2 == 0) == white ? $1 : nil }
    }

    var body: some View {
        let w = side(true), b = side(false)
        List {
            Section {
                row("Accuracy", accuracy(w), accuracy(b)).font(.headline)
            } header: { row("", "White", "Black") }
            Section {
                ForEach(Rating.allCases, id: \.self) { r in
                    HStack(spacing: 10) {
                        Badge(rating: r, size: 24)
                        row(r.title, "\(w.filter { $0.rating == r }.count)", "\(b.filter { $0.rating == r }.count)")
                    }
                }
            } footer: {
                let left = game.reviews.filter { $0 == nil }.count
                if left > 0 { Text("Still rating \(left) move\(left == 1 ? "" : "s").") }
            }
        }
    }

    private func accuracy(_ r: [Review]) -> String {
        r.isEmpty ? "–" : String(format: "%.1f", r.map(\.accuracy).reduce(0, +) / Double(r.count))
    }

    private func row(_ title: String, _ a: String, _ b: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(a).monospacedDigit().frame(width: 62)
            Text(b).monospacedDigit().frame(width: 62)
        }
    }
}
