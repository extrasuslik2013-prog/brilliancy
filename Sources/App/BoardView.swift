import SwiftUI

extension Rating {
    var color: Color {
        switch self {
        case .brilliant: Color(red: 0.11, green: 0.73, blue: 0.67)
        case .strong: Color(red: 0.36, green: 0.56, blue: 0.80)
        case .book: Color(red: 0.72, green: 0.53, blue: 0.38)
        case .best: Color(red: 0.42, green: 0.68, blue: 0.26)
        case .good: Color(red: 0.54, green: 0.69, blue: 0.45)
        case .inaccuracy: Color(red: 0.93, green: 0.72, blue: 0.13)
        case .mistake: Color(red: 0.93, green: 0.54, blue: 0.20)
        case .blunder: Color(red: 0.88, green: 0.22, blue: 0.18)
        }
    }
}

struct Badge: View {
    let rating: Rating
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(rating.color)
            switch rating {
            case .brilliant: glyph("!!")
            case .strong: glyph("!")
            case .book: Image(systemName: "book.fill").font(.system(size: size * 0.48, weight: .bold))
            case .best: Image(systemName: "star.fill").font(.system(size: size * 0.52, weight: .bold))
            case .good: Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .black))
            case .inaccuracy: glyph("?!")
            case .mistake: glyph("?")
            case .blunder: glyph("??")
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .accessibilityLabel(rating.title)
    }

    private func glyph(_ s: String) -> some View {
        Text(s).font(.system(size: size * 0.66, weight: .black, design: .rounded)).tracking(-size * 0.03).fixedSize()
    }
}

struct Arrow: Shape {
    var from: CGPoint
    var to: CGPoint
    var width: CGFloat

    func path(in rect: CGRect) -> Path {
        let a = atan2(to.y - from.y, to.x - from.x)
        let length = hypot(to.x - from.x, to.y - from.y)
        let head = width * 1.9, start = width * 1.4
        var p = Path()
        p.addLines([CGPoint(x: start, y: -width / 2), CGPoint(x: length - head, y: -width / 2), CGPoint(x: length - head, y: -width * 1.15),
                    CGPoint(x: length, y: 0), CGPoint(x: length - head, y: width * 1.15), CGPoint(x: length - head, y: width / 2),
                    CGPoint(x: start, y: width / 2)])
        p.closeSubpath()
        return p.applying(CGAffineTransform(translationX: from.x, y: from.y).rotated(by: a))
    }
}

struct BoardView: View {
    let game: Game
    let flipped: Bool
    let showHint: Bool

    @State private var selected: Int?
    @State private var wasSelected = false
    @State private var dragging: (square: Int, point: CGPoint)?
    @State private var touching = false
    @State private var promotion: Move?

    private let light = Color(red: 0.93, green: 0.92, blue: 0.84)
    private let dark = Color(red: 0.45, green: 0.58, blue: 0.36)

    var body: some View {
        GeometryReader { geo in
            let cell = geo.size.width / 8
            let pos = game.position
            let targets = selected.map { s in Set(pos.legalMoves().filter { $0.from == s }.map(\.to)) } ?? []
            ZStack(alignment: .topLeading) {
                squares(cell, pos)
                ForEach(Array(targets), id: \.self) { t in
                    Group {
                        if pos.squares[t] == nil { Circle().fill(.black.opacity(0.2)).padding(cell * 0.33) }
                        else { Circle().strokeBorder(.black.opacity(0.2), lineWidth: cell * 0.09) }
                    }
                    .frame(width: cell, height: cell).position(center(t, cell))
                }
                pieces(cell, pos)
                arrows(cell)
                if let m = game.lastMove, let r = game.lastReview, dragging == nil {
                    let c = center(m.to, cell), half = cell * 0.23
                    Badge(rating: r.rating, size: cell * 0.46)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .position(x: min(c.x + cell * 0.42, geo.size.width - half), y: max(c.y - cell * 0.42, half))
                        .transition(.scale.combined(with: .opacity))
                        .id("\(game.cursor)")
                }
                if let promotion { picker(promotion, cell) }
            }
            .contentShape(Rectangle())
            .gesture(touch(cell))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("board")
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: game.cursor) { selected = nil; promotion = nil }
        .onChange(of: game.moves) { selected = nil; promotion = nil }
    }

    private func center(_ s: Int, _ cell: CGFloat) -> CGPoint {
        let f = flipped ? 7 - s % 8 : s % 8, r = flipped ? s / 8 : 7 - s / 8
        return CGPoint(x: (CGFloat(f) + 0.5) * cell, y: (CGFloat(r) + 0.5) * cell)
    }

    private func square(at p: CGPoint, _ cell: CGFloat) -> Int? {
        let x = Int(floor(p.x / cell)), y = Int(floor(p.y / cell))
        guard (0..<8).contains(x), (0..<8).contains(y) else { return nil }
        return flipped ? y * 8 + 7 - x : (7 - y) * 8 + x
    }

    private func squares(_ cell: CGFloat, _ pos: Position) -> some View {
        let mark = game.lastReview?.rating.color ?? Color(red: 0.96, green: 0.85, blue: 0.25)
        let checked = pos.isCheck ? pos.kingSquare(white: pos.whiteToMove) : nil
        return ForEach(0..<64, id: \.self) { s in
            let isLight = (s % 8 + s / 8) % 2 == 1
            let ink = isLight ? dark : light
            ZStack {
                isLight ? light : dark
                if s == game.lastMove?.from || s == game.lastMove?.to { mark.opacity(0.55) }
                if s == selected { Color.yellow.opacity(0.5) }
                if s == checked { RadialGradient(colors: [.red.opacity(0.9), .red.opacity(0)], center: .center, startRadius: 0, endRadius: cell * 0.6) }
            }
            .overlay(alignment: .topLeading) {
                if s % 8 == (flipped ? 7 : 0) {
                    Text("\(s / 8 + 1)").font(.system(size: cell * 0.22, weight: .bold)).foregroundStyle(ink).padding(cell * 0.04)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if s / 8 == (flipped ? 7 : 0) {
                    Text(squareName(s).prefix(1)).font(.system(size: cell * 0.22, weight: .bold)).foregroundStyle(ink).padding(cell * 0.04)
                }
            }
            .frame(width: cell, height: cell)
            .position(center(s, cell))
        }
    }

    private struct Placed: Identifiable { let id: Int; let square: Int; let piece: Piece }

    private func pieces(_ cell: CGFloat, _ pos: Position) -> some View {
        let ids = game.pieceIDs[game.cursor]
        let placed = (0..<64).compactMap { s in pos.squares[s].flatMap { p in ids[s].map { Placed(id: $0, square: s, piece: p) } } }.sorted { $0.id < $1.id }
        return ForEach(placed) { p in
            let held = dragging?.square == p.square
            let c = center(p.square, cell)
            Image(p.piece.asset)
                .resizable()
                .frame(width: cell, height: cell)
                .scaleEffect(held ? 1.7 : 1)
                .position(held ? CGPoint(x: dragging!.point.x, y: dragging!.point.y - cell * 0.6) : c)
                .zIndex(held ? 2 : p.id == ids[game.lastMove?.to ?? 0] ? 1 : 0)
                .accessibilityLabel("\(p.piece.white ? "White" : "Black") \(p.piece.kind.name) \(squareName(p.square))")
        }
    }

    @ViewBuilder private func arrows(_ cell: CGFloat) -> some View {
        if showHint, let m = game.bestHere {
            Arrow(from: center(m.from, cell), to: center(m.to, cell), width: cell * 0.2).fill(Rating.strong.color.opacity(0.85))
        } else if let r = game.lastReview, r.rating.isBad, let m = r.best {
            Arrow(from: center(m.from, cell), to: center(m.to, cell), width: cell * 0.2).fill(Rating.best.color.opacity(0.85))
        }
    }

    private func touch(_ cell: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard promotion == nil else { return }
                if !touching {
                    touching = true
                    guard let s = square(at: v.startLocation, cell), let p = game.position.squares[s], p.white == game.position.whiteToMove else { return }
                    wasSelected = selected == s
                    selected = s
                }
                let far = hypot(v.translation.width, v.translation.height) > 8
                if let s = selected, dragging != nil || (far && square(at: v.startLocation, cell) == s) { dragging = (s, v.location) }
            }
            .onEnded { v in
                let dragged = dragging != nil
                let point = dragged ? CGPoint(x: v.location.x, y: v.location.y) : v.startLocation
                touching = false
                guard promotion == nil else { promotion = nil; return }
                let target = square(at: point, cell)
                if let s = selected, let t = target, t != s {
                    let options = game.position.legalMoves().filter { $0.from == s && $0.to == t }
                    if options.count > 1 { promotion = options[0] }
                    else if let m = options.first { commit(m, animated: !dragged) }
                    else if !dragged { selected = nil }
                } else if !dragged, target == selected, wasSelected {
                    selected = nil
                }
                wasSelected = false
                withAnimation(.snappy(duration: 0.15)) { dragging = nil }
            }
    }

    private func commit(_ m: Move, animated: Bool) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(animated ? .snappy(duration: 0.2) : nil) { game.play(m) }
    }

    private func picker(_ m: Move, _ cell: CGFloat) -> some View {
        ZStack {
            Color.black.opacity(0.45)
            HStack(spacing: 4) {
                ForEach([Kind.queen, .rook, .bishop, .knight], id: \.self) { k in
                    Button { promotion = nil; commit(Move(m.from, m.to, k), animated: true) } label: {
                        Image(Piece(kind: k, white: game.position.whiteToMove).asset).resizable().frame(width: cell * 1.4, height: cell * 1.4)
                    }
                    .accessibilityLabel("Promote to \(k.name)")
                }
            }
            .padding(8)
            .background(light, in: RoundedRectangle(cornerRadius: 12))
        }
        .zIndex(5)
    }
}
