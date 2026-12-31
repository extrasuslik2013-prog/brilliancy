import Foundation

/// Stockfish running inside the app. All searches go through one serial queue.
final class SFEngine: @unchecked Sendable {
    static let shared = SFEngine()
    private let queue = DispatchQueue(label: "stockfish", qos: .userInitiated)
    private var started: Bool?

    private final class Collector {
        var lines: [Int: (depth: Int, line: Line)] = [:]
        let progress: ((Score) -> Void)?
        init(_ p: ((Score) -> Void)?) { progress = p }
    }

    func start(netDirectory: String, threads: Int, completion: @escaping (Bool) -> Void) {
        queue.async {
            if self.started == nil { self.started = sf_start(netDirectory, Int32(threads), 64) != 0 }
            completion(self.started!)
        }
    }

    /// `progress` arrives on the engine's own thread.
    func analyze(moves: [String], ms: Int, progress: ((Score) -> Void)? = nil) async -> Analysis? {
        await withCheckedContinuation { done in
            queue.async {
                guard self.started == true else { return done.resume(returning: nil) }
                let box = Collector(progress)
                sf_analyze(Position.startFEN, moves.joined(separator: " "), Int32(ms), 24, 2, { ctx, rank, depth, cp, hasMate, mate, move in
                    let box = Unmanaged<Collector>.fromOpaque(ctx!).takeUnretainedValue()
                    let score = Score(cp: Int(cp), mate: hasMate != 0 ? Int(mate) : nil)
                    box.lines[Int(rank)] = (Int(depth), Line(move: String(cString: move!), score: score))
                    if rank == 1 { box.progress?(score) }
                }, Unmanaged.passUnretained(box).toOpaque())
                guard let first = box.lines[1] else { return done.resume(returning: nil) }
                var lines = [first.line]
                if let second = box.lines[2], second.line.move != first.line.move { lines.append(second.line) }
                done.resume(returning: Analysis(lines: lines, score: first.line.score, depth: first.depth))
            }
        }
    }

    func stop() { sf_stop() }
}
