import SwiftUI

enum Speed: Int, CaseIterable, Identifiable {
    case fast = 400, normal = 1000, deep = 3000
    var id: Int { rawValue }
    var title: String { ["Fast", "Normal", "Deep"][Speed.allCases.firstIndex(of: self)!] }
}

@MainActor @Observable
final class Game {
    private(set) var moves: [Move] = []
    private(set) var sans: [String] = []
    private(set) var positions: [Position] = [.start]
    /// Stable identity for every piece, so the board can slide them.
    private(set) var pieceIDs: [[Int?]] = [Game.startIDs]
    private(set) var analyses: [Analysis?] = [nil]
    private(set) var reviews: [Review?] = []
    var cursor = 0
    private(set) var live: (ply: Int, score: Score)?
    private(set) var engineFailed = false
    var speed: Speed { didSet { UserDefaults.standard.set(speed.rawValue, forKey: "speed") } }

    @ObservationIgnored private var ready = false
    @ObservationIgnored private var running = false
    @ObservationIgnored private var analysingPly = -1

    private static let startIDs: [Int?] = Position.start.squares.enumerated().map { $1 == nil ? nil : $0 }

    init() {
        speed = Speed(rawValue: UserDefaults.standard.integer(forKey: "speed")) ?? .normal
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-demo"), i + 1 < args.count {
            args[i + 1].split(separator: ",").compactMap { Move(uci: String($0)) }.forEach { append($0) }
        } else {
            restore()
        }
        cursor = moves.count
        SFEngine.shared.start(netDirectory: Bundle.main.resourcePath!, threads: max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))) { ok in
            Task { @MainActor in
                self.ready = ok
                self.engineFailed = !ok
                self.pump()
            }
        }
    }

    var position: Position { positions[cursor] }
    var lastMove: Move? { cursor > 0 ? moves[cursor - 1] : nil }
    var lastReview: Review? { cursor > 0 ? reviews[cursor - 1] : nil }
    var bestHere: Move? { analyses[cursor]?.lines.first.flatMap { Move(uci: $0.move) } }

    /// Score of the shown position from White's side.
    var whiteScore: Score? {
        let s = analyses[cursor]?.score ?? (live?.ply == cursor ? live?.score : nil)
        return position.whiteToMove ? s : s?.flipped
    }
    /// A mate score of zero has no sign, so checkmate is worked out from the side to move.
    var whiteWin: Double? {
        if position.ending == .checkmate { return position.whiteToMove ? 0 : 1 }
        return whiteScore?.win
    }

    func play(_ m: Move) {
        guard position.legalMoves().contains(m) else { return }
        if cursor < moves.count {
            if moves[cursor] == m { cursor += 1; return }
            truncate(to: cursor)
        }
        append(m)
        cursor = moves.count
        save()
        pump()
    }

    func undo() {
        guard cursor > 0 else { return }
        truncate(to: cursor - 1)
        cursor = moves.count
        save()
        pump()
    }

    func reset() {
        truncate(to: 0)
        cursor = 0
        save()
        pump()
    }

    /// Throws the ratings away and rates the whole game again at the current speed.
    func rerate() {
        if analysingPly >= 0 { SFEngine.shared.stop() }
        analysingPly = -1
        analyses = analyses.map { _ in nil }
        reviews = reviews.map { _ in nil }
        live = nil
        pump()
    }

    private func append(_ m: Move) {
        let p = positions.last!
        guard p.legalMoves().contains(m) else { return }
        var ids = pieceIDs.last!
        if let c = p.capturedSquare(m) { ids[c] = nil }
        if let r = p.castlingRook(m) { ids[r.to] = ids[r.from]; ids[r.from] = nil }
        ids[m.to] = ids[m.from]
        ids[m.from] = nil
        moves.append(m)
        sans.append(p.san(m))
        positions.append(p.applying(m))
        pieceIDs.append(ids)
        analyses.append(nil)
        reviews.append(nil)
    }

    private func truncate(to n: Int) {
        guard n < moves.count else { return }
        cursor = min(cursor, n)
        moves.removeSubrange(n...)
        sans.removeSubrange(n...)
        reviews.removeSubrange(n...)
        positions.removeSubrange((n + 1)...)
        pieceIDs.removeSubrange((n + 1)...)
        analyses.removeSubrange((n + 1)...)
        if analysingPly > n { analysingPly = -1; SFEngine.shared.stop() }
    }

    private func save() { UserDefaults.standard.set(moves.map(\.uci), forKey: "moves") }
    private func restore() { (UserDefaults.standard.stringArray(forKey: "moves") ?? []).compactMap(Move.init(uci:)).forEach(append) }

    /// Analyses every position that still needs it, oldest first, then stops.
    private func pump() {
        guard ready, !running else { return }
        running = true
        Task {
            while let ply = analyses.firstIndex(where: { $0 == nil }) {
                if let end = positions[ply].ending {
                    analyses[ply] = .over(end)
                } else {
                    analysingPly = ply
                    let line = Array(moves.prefix(ply))
                    let result = await SFEngine.shared.analyze(moves: line.map(\.uci), ms: speed.rawValue) { score in
                        Task { @MainActor in if self.analysingPly == ply { self.live = (ply, score) } }
                    }
                    // Moves may have been taken back while the engine was thinking.
                    let current = analysingPly == ply && Array(moves.prefix(ply)) == line
                    analysingPly = -1
                    guard current else { continue }
                    guard let result else { engineFailed = true; break }
                    analyses[ply] = result
                }
                rate(ply - 1)
                rate(ply)
            }
            running = false
        }
    }

    private func rate(_ i: Int) {
        guard moves.indices.contains(i), reviews[i] == nil, let a = analyses[i], let b = analyses[i + 1] else { return }
        let recapture = i > 0 && positions[i - 1].capturedSquare(moves[i - 1]) != nil && moves[i - 1].to == moves[i].to
        let r = Classifier.review(positions[i], moves[i], before: a, after: b, recapture: recapture)
        withAnimation(.bouncy(duration: 0.35)) { reviews[i] = r }
        guard i == cursor - 1 else { return }
        switch r.rating {
        case .brilliant, .strong: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .blunder: UINotificationFeedbackGenerator().notificationOccurred(.error)
        default: break
        }
    }
}
