import Foundation

enum Kind: Int, Codable {
    case pawn = 1, knight, bishop, rook, queen, king
    var value: Int { [0, 1, 3, 3, 5, 9, 100][rawValue] }
    var letter: String { ["", "P", "N", "B", "R", "Q", "K"][rawValue] }
    var name: String { ["", "pawn", "knight", "bishop", "rook", "queen", "king"][rawValue] }
}

struct Piece: Equatable {
    var kind: Kind
    var white: Bool
    var asset: String { (white ? "w" : "b") + kind.letter }
}

/// Squares are 0...63 with a1 = 0, h1 = 7, a8 = 56.
func squareName(_ s: Int) -> String { String("abcdefgh"[String.Index(utf16Offset: s % 8, in: "abcdefgh")]) + "\(s / 8 + 1)" }
func squareIndex(_ n: Substring) -> Int? {
    let u = Array(n.utf8)
    guard u.count == 2, (97...104).contains(u[0]), (49...56).contains(u[1]) else { return nil }
    return Int(u[0] - 97) + Int(u[1] - 49) * 8
}

struct Move: Hashable {
    var from: Int
    var to: Int
    var promo: Kind? = nil
    var uci: String { squareName(from) + squareName(to) + (promo?.letter.lowercased() ?? "") }

    init(_ from: Int, _ to: Int, _ promo: Kind? = nil) { self.from = from; self.to = to; self.promo = promo }
    init?(uci: String) {
        guard uci.count >= 4, let f = squareIndex(uci.prefix(2)), let t = squareIndex(uci.dropFirst(2).prefix(2)) else { return nil }
        from = f; to = t
        switch uci.dropFirst(4).first {
        case "q": promo = .queen
        case "r": promo = .rook
        case "b": promo = .bishop
        case "n": promo = .knight
        default: promo = nil
        }
    }
}

struct Position {
    var squares = [Piece?](repeating: nil, count: 64)
    var whiteToMove = true
    /// 1 = white short, 2 = white long, 4 = black short, 8 = black long
    var castling = 0
    var ep: Int? = nil

    static let startFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    static let start = Position(fen: startFEN)!

    init?(fen: String) {
        let parts = fen.split(separator: " ")
        guard parts.count >= 4 else { return nil }
        var rank = 7, file = 0
        for c in parts[0] {
            if c == "/" { rank -= 1; file = 0; continue }
            if let n = c.wholeNumberValue { file += n; continue }
            guard let i = "pnbrqk".firstIndex(of: Character(c.lowercased())), rank >= 0, file < 8 else { return nil }
            let k = Kind(rawValue: "pnbrqk".distance(from: "pnbrqk".startIndex, to: i) + 1)!
            squares[rank * 8 + file] = Piece(kind: k, white: c.isUppercase)
            file += 1
        }
        whiteToMove = parts[1] == "w"
        for (c, bit) in [("K", 1), ("Q", 2), ("k", 4), ("q", 8)] where parts[2].contains(c) { castling |= bit }
        ep = squareIndex(parts[3])
    }

    private static let knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    private static let straight = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    private static let diagonal = [(1, 1), (1, -1), (-1, 1), (-1, -1)]

    private static func step(_ s: Int, _ d: (Int, Int)) -> Int? {
        let f = s % 8 + d.0, r = s / 8 + d.1
        return (0..<8).contains(f) && (0..<8).contains(r) ? r * 8 + f : nil
    }

    func isAttacked(_ s: Int, byWhite: Bool) -> Bool {
        for d in [(-1, byWhite ? -1 : 1), (1, byWhite ? -1 : 1)] {
            if let t = Self.step(s, d), squares[t] == Piece(kind: .pawn, white: byWhite) { return true }
        }
        for d in Self.knightSteps {
            if let t = Self.step(s, d), squares[t] == Piece(kind: .knight, white: byWhite) { return true }
        }
        for (dirs, slider) in [(Self.straight, Kind.rook), (Self.diagonal, Kind.bishop)] {
            for d in dirs {
                var cur = Self.step(s, d), first = true
                while let t = cur {
                    if let p = squares[t] {
                        if p.white == byWhite, p.kind == slider || p.kind == .queen || (first && p.kind == .king) { return true }
                        break
                    }
                    first = false
                    cur = Self.step(t, d)
                }
            }
        }
        return false
    }

    func kingSquare(white: Bool) -> Int? { squares.firstIndex(of: Piece(kind: .king, white: white)) }
    func inCheck(white: Bool) -> Bool { kingSquare(white: white).map { isAttacked($0, byWhite: !white) } ?? false }
    var isCheck: Bool { inCheck(white: whiteToMove) }

    private func pseudoMoves() -> [Move] {
        var out: [Move] = []
        let me = whiteToMove
        for s in 0..<64 {
            guard let p = squares[s], p.white == me else { continue }
            switch p.kind {
            case .pawn:
                let up = me ? 1 : -1
                func add(_ t: Int) {
                    if t / 8 == (me ? 7 : 0) { for k in [Kind.queen, .rook, .bishop, .knight] { out.append(Move(s, t, k)) } }
                    else { out.append(Move(s, t)) }
                }
                if let t = Self.step(s, (0, up)), squares[t] == nil {
                    add(t)
                    if s / 8 == (me ? 1 : 6), let t2 = Self.step(t, (0, up)), squares[t2] == nil { add(t2) }
                }
                for dx in [-1, 1] {
                    if let t = Self.step(s, (dx, up)) {
                        if let q = squares[t] { if q.white != me { add(t) } } else if t == ep { add(t) }
                    }
                }
            case .knight, .king:
                for d in p.kind == .knight ? Self.knightSteps : Self.straight + Self.diagonal {
                    if let t = Self.step(s, d), squares[t]?.white != me { out.append(Move(s, t)) }
                }
                if p.kind == .king, s == (me ? 4 : 60), !isAttacked(s, byWhite: !me) {
                    let rook = Piece(kind: .rook, white: me)
                    if castling & (me ? 1 : 4) != 0, squares[s + 3] == rook, squares[s + 1] == nil, squares[s + 2] == nil,
                       !isAttacked(s + 1, byWhite: !me) { out.append(Move(s, s + 2)) }
                    if castling & (me ? 2 : 8) != 0, squares[s - 4] == rook, squares[s - 1] == nil, squares[s - 2] == nil,
                       squares[s - 3] == nil, !isAttacked(s - 1, byWhite: !me) { out.append(Move(s, s - 2)) }
                }
            case .bishop, .rook, .queen:
                let dirs = p.kind == .bishop ? Self.diagonal : p.kind == .rook ? Self.straight : Self.straight + Self.diagonal
                for d in dirs {
                    var cur = Self.step(s, d)
                    while let t = cur {
                        if let q = squares[t] { if q.white != me { out.append(Move(s, t)) }; break }
                        out.append(Move(s, t))
                        cur = Self.step(t, d)
                    }
                }
            }
        }
        return out
    }

    func legalMoves() -> [Move] { pseudoMoves().filter { !applying($0).inCheck(white: whiteToMove) } }

    /// The rook hop that goes with a castling move.
    func castlingRook(_ m: Move) -> (from: Int, to: Int)? {
        guard squares[m.from]?.kind == .king, abs(m.to - m.from) == 2 else { return nil }
        return m.to > m.from ? (m.from + 3, m.from + 1) : (m.from - 4, m.from - 1)
    }

    func capturedSquare(_ m: Move) -> Int? {
        if squares[m.to] != nil { return m.to }
        if squares[m.from]?.kind == .pawn, m.to == ep { return m.to + (whiteToMove ? -8 : 8) }
        return nil
    }

    func applying(_ m: Move) -> Position {
        var n = self
        guard let p = squares[m.from] else { return n }
        if let c = capturedSquare(m) { n.squares[c] = nil }
        if let r = castlingRook(m) { n.squares[r.to] = n.squares[r.from]; n.squares[r.from] = nil }
        n.squares[m.from] = nil
        n.squares[m.to] = m.promo.map { Piece(kind: $0, white: p.white) } ?? p
        for s in [m.from, m.to] {
            switch s {
            case 4: n.castling &= ~3
            case 60: n.castling &= ~12
            case 7: n.castling &= ~1
            case 0: n.castling &= ~2
            case 63: n.castling &= ~4
            case 56: n.castling &= ~8
            default: break
            }
        }
        n.ep = p.kind == .pawn && abs(m.to - m.from) == 16 ? (m.from + m.to) / 2 : nil
        n.whiteToMove.toggle()
        return n
    }

    func san(_ m: Move) -> String {
        guard let p = squares[m.from] else { return m.uci }
        let next = applying(m)
        var s: String
        if castlingRook(m) != nil {
            s = m.to > m.from ? "O-O" : "O-O-O"
        } else {
            let takes = capturedSquare(m) != nil
            if p.kind == .pawn {
                s = takes ? squareName(m.from).prefix(1) + "x" : ""
            } else {
                s = p.kind.letter
                let rivals = legalMoves().filter { $0.to == m.to && $0.from != m.from && squares[$0.from] == p }
                if !rivals.isEmpty {
                    let name = squareName(m.from)
                    if !rivals.contains(where: { $0.from % 8 == m.from % 8 }) { s += name.prefix(1) }
                    else if !rivals.contains(where: { $0.from / 8 == m.from / 8 }) { s += name.suffix(1) }
                    else { s += name }
                }
                if takes { s += "x" }
            }
            s += squareName(m.to)
            if let k = m.promo { s += "=" + k.letter }
        }
        if next.isCheck { s += next.legalMoves().isEmpty ? "#" : "+" }
        return s
    }

    enum Ending { case checkmate, stalemate, deadPosition }
    var ending: Ending? {
        if legalMoves().isEmpty { return isCheck ? .checkmate : .stalemate }
        let rest = squares.compactMap { $0 }.filter { $0.kind != .king }
        if rest.isEmpty || (rest.count == 1 && (rest[0].kind == .bishop || rest[0].kind == .knight)) { return .deadPosition }
        return nil
    }

    /// Points the side to move wins by capturing on a square, with every recapture played out.
    func exchangeGain(on s: Int) -> Int {
        guard let victim = squares[s] else { return 0 }
        let takes = legalMoves().filter { $0.to == s }
        guard let m = takes.min(by: { squares[$0.from]!.kind.value < squares[$1.from]!.kind.value }) else { return 0 }
        return max(0, victim.kind.value - applying(m).exchangeGain(on: s))
    }
}
