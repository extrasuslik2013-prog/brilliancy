import Foundation

/// Known opening positions and their names, made by tools/book.py.
enum Book {
    private static var names: [String: String] = [:]

    static func load(_ path: String) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        for row in text.split(separator: "\n") {
            guard let tab = row.firstIndex(of: "\t") else { continue }
            names[String(row[..<tab])] = String(row[row.index(after: tab)...])
        }
    }
    static var count: Int { names.count }
    static func name(_ p: Position) -> String? { names[p.bookKey] }
}

extension Position {
    /// The first three fields of the FEN. En passant is left out, so move order does not matter.
    var bookKey: String {
        var s = ""
        for rank in stride(from: 7, through: 0, by: -1) {
            var gap = 0
            for file in 0..<8 {
                guard let p = squares[rank * 8 + file] else { gap += 1; continue }
                if gap > 0 { s += "\(gap)"; gap = 0 }
                s += p.white ? p.kind.letter : p.kind.letter.lowercased()
            }
            if gap > 0 { s += "\(gap)" }
            if rank > 0 { s += "/" }
        }
        let rights = [(1, "K"), (2, "Q"), (4, "k"), (8, "q")].filter { castling & $0.0 != 0 }.map(\.1).joined()
        return s + (whiteToMove ? " w " : " b ") + (rights.isEmpty ? "-" : rights)
    }
}
