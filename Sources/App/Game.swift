import SwiftUI

enum Speed: Int, CaseIterable, Identifiable {
    case fast = 400, normal = 1000, deep = 3000
    var id: Int { rawValue }
    var title: String { ["Fast", "Normal", "Deep"][Speed.allCases.firstIndex(of: self)!] }
}

/// Search limits, chosen by comparing ratings with a much deeper search.
private enum Budget {
    static let scanNodes = 300_000, scanMs = 250
    static let deepLines = 3
    static let widenMs = 4000
}

@MainActor @Observable
final class Game {
    private(set) var moves: [Move] = []
    private(set) var sans: [String] = []
    private(set) var positions: [Position] = [.start]
    /// Stable identity for every piece, so the board can slide them.
    private(set) var pieceIDs: [[Int?]] = [Game.startIDs]
    /// A quick score for every legal move of each position, made while the player thinks, so a rating is ready at once.
    private(set) var scans: [Analysis?] = [nil]
    /// The long search of each position, which settles the ratings.
    private(set) var analyses: [Analysis?] = [nil]
    private(set) var reviews: [Review?] = []
    private(set) var settled: [Bool] = []
    /// Opening name after each move, for as long as the game stays in the book.
    private var openings: [String?] = []
    var cursor = 0 { didSet { if cursor != oldValue { pump() } } }
    private(set) var live: (ply: Int, score: Score)?
    private(set) var engineFailed = false
    var speed: Speed { didSet { UserDefaults.standard.set(speed.rawValue, forKey: "speed") } }

    @ObservationIgnored private var ready = false
    @ObservationIgnored private var running = false
    @ObservationIgnored private var work: Work?
    @ObservationIgnored private var widened = -1

    private enum Stage { case scan, deep, widen }
    private struct Work { let ply: Int; let stage: Stage; let job = SFEngine.Job() }

    private static let startIDs: [Int?] = Position.start.squares.enumerated().map { $1 == nil ? nil : $0 }

    init() {
        speed = Speed(rawValue: UserDefaults.standard.integer(forKey: "speed")) ?? .normal
        Book.load(Bundle.main.path(forResource: "book", ofType: "tsv") ?? "")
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
    var bestHere: Move? { (analyses[cursor] ?? scans[cursor])?.lines.first.flatMap { Move(uci: $0.move) } }

    /// Score of the shown position from White's side.
    var whiteScore: Score? {
        let s = analyses[cursor]?.score ?? (live?.ply == cursor ? live?.score : nil) ?? scans[cursor]?.score ?? scoreFromLastScan
        return position.whiteToMove ? s : s?.flipped
    }
    private var scoreFromLastScan: Score? {
        guard cursor > 0 else { return nil }
        let uci = moves[cursor - 1].uci
        return scans[cursor - 1]?.lines.first { $0.move == uci }?.score.flipped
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
        // The new position comes first. A scan is left to finish, as it is short and may hold this move's rating.
        if let work, work.stage != .scan { work.job.cancel() }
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
        drop { _ in true }
        for i in positions.indices where positions[i].ending == nil { scans[i] = nil; analyses[i] = nil }
        reviews = reviews.map { _ in nil }
        settled = settled.map { _ in false }
        live = nil
        widened = -1
        for i in moves.indices { rate(i) }
        pump()
    }

    /// Calls off the running search and ignores its result.
    private func drop(where stale: (Int) -> Bool) {
        guard let w = work, stale(w.ply) else { return }
        work = nil
        w.job.cancel()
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
        let next = p.applying(m)
        positions.append(next)
        pieceIDs.append(ids)
        openings.append(moves.count == 1 || openings.last! != nil ? Book.name(next) : nil)
        let over = next.ending.map(Analysis.over)
        scans.append(over)
        analyses.append(over)
        reviews.append(nil)
        settled.append(false)
        rate(moves.count - 1, animated: false)
    }

    private func truncate(to n: Int) {
        guard n < moves.count else { return }
        cursor = min(cursor, n)
        moves.removeSubrange(n...)
        sans.removeSubrange(n...)
        reviews.removeSubrange(n...)
        settled.removeSubrange(n...)
        openings.removeSubrange(n...)
        positions.removeSubrange((n + 1)...)
        pieceIDs.removeSubrange((n + 1)...)
        scans.removeSubrange((n + 1)...)
        analyses.removeSubrange((n + 1)...)
        if widened > n { widened = -1 }
        if let l = live, l.ply > n { live = nil }
        drop { $0 > n }
    }

    private func save() { UserDefaults.standard.set(moves.map(\.uci), forKey: "moves") }
    private func restore() { (UserDefaults.standard.stringArray(forKey: "moves") ?? []).compactMap(Move.init(uci:)).forEach(append) }

    /// What the engine should do next: the position on the board first, then the rest of the game.
    private func nextWork() -> Work? {
        let order = [cursor - 1, cursor].filter { $0 >= 0 } + positions.indices
        if let i = order.first(where: { scans[$0] == nil && ($0 == cursor || $0 == moves.count || !settled[$0]) }) { return Work(ply: i, stage: .scan) }
        if let i = order.first(where: { analyses[$0] == nil }) { return Work(ply: i, stage: .deep) }
        // Nothing left to settle, so sharpen the scores of the moves that could be played next.
        if cursor == moves.count, widened != cursor, position.ending == nil { return Work(ply: cursor, stage: .widen) }
        return nil
    }

    private func pump() {
        guard ready, !running else { return }
        running = true
        Task {
            while let w = nextWork() {
                work = w
                let ply = w.ply
                let progress: (Score) -> Void = { score in
                    Task { @MainActor in if self.work?.job === w.job { self.live = (ply, score) } }
                }
                let line = moves.prefix(ply).map(\.uci)
                let result = switch w.stage {
                case .scan: await SFEngine.shared.analyze(moves: line, ms: Budget.scanMs, nodes: Budget.scanNodes, lines: .max, job: w.job)
                case .deep: await SFEngine.shared.analyze(moves: line, ms: speed.rawValue, lines: Budget.deepLines, job: w.job, progress: progress)
                case .widen: await SFEngine.shared.analyze(moves: line, ms: Budget.widenMs, lines: .max, job: w.job)
                }
                // Moves may have been taken back while the engine was thinking.
                guard work?.job === w.job else { continue }
                work = nil
                let cut = w.job.cancelled
                guard let result else {
                    if cut { continue }
                    engineFailed = true
                    break
                }
                switch w.stage {
                case .scan: scans[ply] = result
                case .deep: if !cut { analyses[ply] = result }
                case .widen:
                    widened = ply
                    if result.depth > scans[ply]?.depth ?? 0 { scans[ply] = result }
                }
                rate(ply - 1)
                rate(ply)
            }
            running = false
        }
    }

    private func rate(_ i: Int, animated: Bool = true) {
        guard moves.indices.contains(i), !settled[i] else { return }
        let first = reviews[i] == nil
        if let name = openings[i] {
            reviews[i] = .book(name)
            settled[i] = true
            return
        }
        let recapture = i > 0 && positions[i - 1].capturedSquare(moves[i - 1]) != nil && moves[i - 1].to == moves[i].to
        guard let r = Classifier.review(positions[i], moves[i], scan: scans[i], deep: analyses[i], after: analyses[i + 1], recapture: recapture) else { return }
        settled[i] = r.settled
        let review = r.settled ? Classifier.steady(reviews[i], r.review) : r.review
        if reviews[i] != review { withAnimation(animated ? .bouncy(duration: 0.35) : nil) { reviews[i] = review } }
        guard first, ready, i == moves.count - 1 else { return }
        switch review.rating {
        case .brilliant, .strong: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .blunder: UINotificationFeedbackGenerator().notificationOccurred(.error)
        default: break
        }
    }
}
