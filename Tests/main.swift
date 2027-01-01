import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }

func perft(_ p: Position, _ d: Int) -> Int {
    let m = p.legalMoves()
    return d == 1 ? m.count : m.reduce(0) { $0 + perft(p.applying($1), d - 1) }
}

/// Plays SAN text by matching it against generated SAN, which tests both directions.
func play(_ text: String) -> [Move] {
    var p = Position.start, out: [Move] = []
    for t in text.split(separator: " ") {
        guard let m = p.legalMoves().first(where: { p.san($0) == t }) else { check(false, "SAN \(t)"); break }
        out.append(m); p = p.applying(m)
    }
    return out
}

/// The settled ratings, and the instant ones that only know the quick scan made before the move.
func reviewAll(_ moves: [Move], ms: Int) async -> (settled: [Review], instant: [Review]) {
    var p = Position.start, positions = [p], analyses: [Analysis] = [], scans: [Analysis] = []
    for m in moves { p = p.applying(m); positions.append(p) }
    for i in 0...moves.count {
        if let e = positions[i].ending { analyses.append(.over(e)); scans.append(.over(e)); continue }
        let line = moves.prefix(i).map(\.uci)
        scans.append(await SFEngine.shared.analyze(moves: line, ms: 2000, nodes: 300_000, lines: .max)!)
        check(scans[i].lines.count == positions[i].legalMoves().count, "scan \(i) scores every move")
        analyses.append(await SFEngine.shared.analyze(moves: line, ms: ms, lines: 3)!)
    }
    func rate(_ i: Int, _ deep: Analysis?, _ after: Analysis?) -> Review {
        let re = i > 0 && positions[i - 1].capturedSquare(moves[i - 1]) != nil && moves[i - 1].to == moves[i].to
        return Classifier.review(positions[i], moves[i], scan: scans[i], deep: deep, after: after, recapture: re)!.review
    }
    return (moves.indices.map { rate($0, analyses[$0], analyses[$0 + 1]) },
            moves.indices.map { rate($0, nil, positions[$0 + 1].ending == nil ? nil : analyses[$0 + 1]) })
}

// Move generator against published node counts.
let kiwi = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
for (fen, d, n) in [(Position.startFEN, 3, 8902), (kiwi, 3, 97862),
                    ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 4, 43238),
                    ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9467),
                    ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62379)] {
    check(perft(Position(fen: fen)!, d) == n, "perft \(n)")
}

// Opening book.
Book.load(CommandLine.arguments[2])
check(Book.count > 3000, "book has \(Book.count) positions")
func opening(_ text: String) -> String? { play(text).reduce(Position.start) { $0.applying($1) }.pipe(Book.name) }
extension Position { func pipe<T>(_ f: (Position) -> T) -> T { f(self) } }
check(opening("e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 a6")?.contains("Najdorf") == true, "Najdorf is named")
check(opening("Nf3 d5 d4 Nf6 c4 e6") == opening("d4 d5 c4 e6 Nf3 Nf6"), "move order does not matter")
check(opening("e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O") != nil, "castling stays in the book")
check(opening("e4 h5 Ba6") == nil && opening("e4 e5 Bc4 Nc6 Qh5 Nf6") == nil, "nonsense is not in the book")

let started = await withCheckedContinuation { c in
    SFEngine.shared.start(netDirectory: CommandLine.arguments[1], threads: 2) { c.resume(returning: $0) }
}
check(started, "engine starts")

let opera = play("e4 e5 Nf3 d6 d4 Bg4 dxe5 Bxf3 Qxf3 dxe5 Bc4 Nf6 Qb3 Qe7 Nc3 c6 Bg5 b5 Nxb5 cxb5 Bxb5+ Nbd7 O-O-O Rd8 Rxd7 Rxd7 Rd1 Qe6 Bxd7+ Nxd7 Qb8+ Nxb8 Rd8#")
let legal = play("e4 e5 Nf3 d6 Bc4 Bg4 Nc3 g6 Nxe5 Bxd1 Bxf7+ Ke7 Nd5#")
let scholar = play("e4 e5 Bc4 Nc6 Qh5 Nf6 Qxf7#")
var allFlips = 0, allMoves = 0
if started {
    for (name, moves) in [("opera", opera), ("legal", legal), ("scholar", scholar)] {
        let (r, quick) = await reviewAll(moves, ms: 500)
        print("--", name)
        for (m, x) in zip(moves, r) { print("  ", m.uci, x.rating.title, String(format: "-%.0f%%", x.loss * 100), x.detail) }
        let flips = zip(r, quick).filter { $0.rating.isBad != $1.rating.isBad }.count
        print("   instant ratings that changed side:", flips, "of", moves.count)
        allFlips += flips; allMoves += moves.count
        switch name {
        case "opera":
            check(r[30].rating == .brilliant, "16.Qb8+ is brilliant")
            check(r[29].rating != .brilliant && r[31].rating == .best, "forced recapture is just best")
            check(r[0].rating == .best || r[0].rating == .good, "1.e4 is fine")
        case "legal":
            check(r[8].rating == .brilliant, "5.Nxe5 is brilliant")
            check(quick[8].rating == .brilliant && quick[9].rating == .blunder, "both are seen instantly")
            check(r[9].rating == .blunder, "5...Bxd1 is a blunder")
        default:
            check(r[5].rating == .blunder, "3...Nf6 is a blunder")
            check(!r[6].rating.isBad && r[6].detail == "Checkmate.", "mate is a good move")
        }
    }
}
if started {
    // About 9% of ratings crossed the good/bad line on the larger desktop benchmark.
    check(Double(allFlips) <= 0.12 * Double(allMoves), "instant ratings hold up: \(allFlips) of \(allMoves) changed side")
    // A cancelled search has to end at once, even when the cancel comes before it starts.
    for wait in [0, 50_000] as [UInt32] {
        let job = SFEngine.Job(), t = Date()
        async let result = SFEngine.shared.analyze(moves: [], ms: 5000, lines: .max, job: job)
        if wait > 0 { usleep(wait) }
        job.cancel()
        _ = await result
        check(Date().timeIntervalSince(t) < 1, "cancel works after \(wait) us")
    }
}
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
