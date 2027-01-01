import Foundation

/// Stockfish running inside the app. All searches go through one serial queue.
final class SFEngine: @unchecked Sendable {
    static let shared = SFEngine()
    private let queue = DispatchQueue(label: "stockfish", qos: .userInitiated)
    private var started: Bool?

    private final class Collector {
        var lines: [Int: (depth: Int, line: Line)] = [:]
        let job: Job
        let progress: ((Score) -> Void)?
        init(_ j: Job, _ p: ((Score) -> Void)?) { job = j; progress = p }
    }

    func start(netDirectory: String, threads: Int, completion: @escaping (Bool) -> Void) {
        queue.async {
            if self.started == nil { self.started = sf_start(netDirectory, Int32(threads), 64) != 0 }
            completion(self.started!)
        }
    }

    /// One search, which can be called off from any thread.
    final class Job: @unchecked Sendable {
        private let lock = NSLock()
        private var off = false
        var cancelled: Bool { lock.withLock { off } }
        func cancel() {
            lock.withLock { off = true }
            sf_stop()
        }
    }

    /// Searches until the first limit is reached. `lines` is how many moves get a score; a big number means all of them.
    /// A cancelled job returns what it has so far, if anything. `progress` arrives on the engine's own thread.
    func analyze(moves: [String], ms: Int, nodes: Int = 0, lines: Int = 2, job: Job = Job(),
                 progress: ((Score) -> Void)? = nil) async -> Analysis? {
        await withCheckedContinuation { done in
            queue.async {
                guard self.started == true, !job.cancelled else { return done.resume(returning: nil) }
                let box = Collector(job, progress)
                sf_analyze(Position.startFEN, moves.joined(separator: " "), Int32(ms), Int64(nodes), 24, Int32(min(lines, 250)), { ctx, rank, depth, cp, hasMate, mate, move in
                    let box = Unmanaged<Collector>.fromOpaque(ctx!).takeUnretainedValue()
                    // A stop that lands just before the search starts is forgotten by Stockfish, so repeat it here.
                    if box.job.cancelled { sf_stop() }
                    let score = Score(cp: Int(cp), mate: hasMate != 0 ? Int(mate) : nil)
                    box.lines[Int(rank)] = (Int(depth), Line(move: String(cString: move!), score: score))
                    if rank == 1 { box.progress?(score) }
                }, Unmanaged.passUnretained(box).toOpaque())
                guard let first = box.lines[1] else { return done.resume(returning: nil) }
                var seen = Set<String>()
                let lines = box.lines.sorted { $0.key < $1.key }.map(\.value.line).filter { seen.insert($0.move).inserted }
                done.resume(returning: Analysis(lines: lines, score: first.line.score, depth: first.depth))
            }
        }
    }
}
