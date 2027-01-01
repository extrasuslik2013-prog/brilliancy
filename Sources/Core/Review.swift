import Foundation

/// An engine score from the side to move's point of view.
struct Score: Codable, Equatable {
    var cp: Int = 0
    /// Moves until mate. Positive: the side to move wins. Zero: the side to move is already mated.
    var mate: Int? = nil

    /// Chance of winning, 0...1 (a draw counts as half).
    var win: Double {
        if let m = mate { return m > 0 ? 1 : 0 }
        return 1 / (1 + exp(-0.00368208 * Double(cp)))
    }
    var flipped: Score { Score(cp: -cp, mate: mate.map { -$0 }) }
}

struct Line: Codable, Equatable {
    var move: String
    var score: Score
}

/// What the engine thinks of one position. `lines` is empty when the game is over there.
struct Analysis: Codable, Equatable {
    var lines: [Line]
    var score: Score
    var depth: Int

    static func over(_ e: Position.Ending) -> Analysis {
        Analysis(lines: [], score: e == .checkmate ? Score(mate: 0) : Score(), depth: 0)
    }
}

enum Rating: Int, Codable, CaseIterable {
    case brilliant, strong, book, best, good, inaccuracy, mistake, blunder

    var title: String {
        switch self {
        case .brilliant: "Brilliant"
        case .strong: "Strong move"
        case .book: "Book move"
        case .best: "Best move"
        case .good: "Good move"
        case .inaccuracy: "Inaccuracy"
        case .mistake: "Mistake"
        case .blunder: "Blunder"
        }
    }
    var isBad: Bool { rawValue >= Rating.inaccuracy.rawValue }
}

struct Review: Equatable {
    var rating: Rating
    /// Winning chance thrown away, 0...1.
    var loss: Double
    var best: Move?
    var detail: String
    static func book(_ name: String) -> Review { Review(rating: .book, loss: 0, best: nil, detail: name) }
    var accuracy: Double { min(100, max(0, 103.1668 * exp(-0.04354 * loss * 100) - 3.1669)) }
}

enum Classifier {
    /// Keeps the rating already on screen when the settled loss is within a point of it. That close to a line, the
    /// difference is engine noise, and on test games this cut visible changes from 9% to 3% with the same accuracy.
    static func steady(_ shown: Review?, _ new: Review) -> Review {
        let range: ClosedRange<Double>? = switch shown?.rating {
        case .best: 0...0.005
        case .good: 0.005...0.05
        case .inaccuracy: 0.05...0.10
        case .mistake: 0.10...0.20
        case .blunder: 0.20...1
        default: nil
        }
        guard let shown, let range, new.rating != shown.rating, new.rating != .brilliant, new.rating != .strong,
              new.loss >= range.lowerBound - 0.01, new.loss <= range.upperBound + 0.01,
              // Its text has to stay true: the engine's own first choice cannot be "Best was ...".
              !(new.loss == 0 && shown.rating != .best) else { return new }
        return Review(rating: shown.rating, loss: new.loss, best: new.best, detail: shown.detail)
    }

    /// The biggest piece the mover leaves to be taken, and its cost net of what the move captured.
    static func sacrifice(_ pos: Position, _ m: Move) -> (net: Int, piece: Kind)? {
        guard m.promo == nil else { return nil }
        let got = pos.capturedSquare(m).flatMap { pos.squares[$0]?.kind.value } ?? 0
        let next = pos.applying(m)
        var worst: (Int, Kind)? = nil
        for s in 0..<64 {
            guard let p = next.squares[s], p.white == pos.whiteToMove, p.kind != .pawn, p.kind != .king else { continue }
            let g = next.exchangeGain(on: s)
            if g > (worst?.0 ?? 0) { worst = (g, p.kind) }
        }
        return worst.map { ($0.0 - got, $0.1) }
    }

    /// `scan` is a quick search that scored every move of `pos`, `deep` a long one of its best few, and `after` a long
    /// one of the position once `move` is played. Rates with whatever is there. `settled` means more search won't help.
    static func review(_ pos: Position, _ move: Move, scan: Analysis?, deep: Analysis?, after: Analysis?, recapture: Bool) -> (review: Review, settled: Bool)? {
        guard let before = deep ?? scan, let top = before.lines.first else { return nil }
        let mates = after?.score.mate == 0
        let bestMove = Move(uci: top.move)
        let isBest = move.uci == top.move
        let second = before.lines.count > 1 ? before.lines[1] : nil
        let bestWin = top.score.win
        let played: Score, loss: Double, settled: Bool
        if mates {
            // Mate on the board outranks an engine line that has not seen it yet.
            (played, loss, settled) = (Score(mate: 1), 0, true)
        } else if let line = deep?.lines.first(where: { $0.move == move.uci }) {
            (played, loss, settled) = (line.score, max(0, bestWin - line.score.win), true)
        } else if let deep, let after {
            (played, loss, settled) = (after.score.flipped, max(0, deep.score.win - after.score.flipped.win), true)
        } else if let scan, let line = scan.lines.first(where: { $0.move == move.uci }) {
            // Both scores come from the same search, so their difference is fair even at low depth.
            // The deep search also proves the move is no better than the last one it listed.
            let floor = deep.flatMap { $0.lines.count > 1 ? bestWin - $0.lines.last!.score.win : nil } ?? 0
            (played, loss, settled) = (line.score, max(0, floor, scan.score.win - line.score.win), false)
        } else { return nil }
        let w = played.win

        var rating: Rating
        var lost: Kind? = nil
        if loss > 0.20 { rating = .blunder }
        else if loss > 0.10 { rating = .mistake }
        else if loss > 0.05 { rating = .inaccuracy }
        else {
            rating = isBest || loss <= 0.005 ? .best : .good
            let choices = pos.legalMoves().count
            let alternative = isBest ? second?.score.win : bestWin
            if choices > 1, loss <= 0.02, w >= 0.5, let alternative, alternative < 0.97,
               let s = sacrifice(pos, move), s.net >= 2 {
                rating = .brilliant
                lost = s.piece
            } else if isBest, choices > 1, let second, bestWin - second.score.win > 0.12, bestWin >= 0.45, !recapture {
                rating = .strong
            }
        }

        var detail = ""
        if mates { detail = "Checkmate." }
        else if rating == .brilliant { detail = "Gives up the \(lost!.name), and it works." }
        else if rating == .strong { detail = "The only move that keeps this result." }
        else if !isBest, let bestMove, rating != .best {
            let name = pos.san(bestMove)
            if let m = top.score.mate, m > 0, (played.mate ?? 0) <= 0 { detail = "Missed mate in \(m) with \(name)." }
            else if let m = played.mate, m < 0, rating.isBad { detail = "Allows mate in \(-m). Best was \(name)." }
            else { detail = "Best was \(name)." }
        }
        return (Review(rating: rating, loss: loss, best: bestMove, detail: detail), settled)
    }
}
