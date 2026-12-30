import BigBrotherCore
import Foundation

/// Feeds camera events from the macOS log: first what was missed, then live.
final class LogWatcher {
    enum Health { case starting, ok, unavailable }

    /// Called on the main queue. `live` is false while catching up on the past.
    var onEvent: ((CameraEvent, Date, _ live: Bool) -> Void)?
    var onCaughtUp: (() -> Void)?
    var onHealth: ((Health) -> Void)?

    private var stream: Process?
    private var pending: [(Date, CameraEvent)] = []
    private var catchingUp = false
    private var failures = 0
    private var since: () -> Date?

    init(since: @escaping () -> Date?) { self.since = since }

    func start() {
        // Start streaming before reading the past, so nothing falls between the two.
        catchingUp = true
        pending = []
        let startedAt = Date()
        stream = run(["stream", "--style", "ndjson", "--level", "default", "--predicate", LogParser.predicate], onEvent: { [weak self] date, event in
            guard let self else { return }
            if self.catchingUp { self.pending.append((date, event)) } else { self.onEvent?(event, date, true) }
        }, onExit: { [weak self] _ in
            guard let self else { return }
            self.stream = nil
            self.failures = Date().timeIntervalSince(startedAt) > 60 ? 1 : self.failures + 1
            if self.failures >= 2 { self.onHealth?(.unavailable) }
            DispatchQueue.main.asyncAfter(deadline: .now() + min(60, Double(self.failures) * 3)) { self.start() }
        })

        let last = since()
        var arguments = ["show", "--style", "ndjson", "--predicate", LogParser.predicate]
        if let last {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
            arguments += ["--start", f.string(from: last)]
        } else {
            arguments += ["--last", "7d"]
        }
        _ = run(arguments, onEvent: { [weak self] date, event in
            if date > last ?? .distantPast { self?.onEvent?(event, date, false) }
        }, onExit: { [weak self] status in
            guard let self else { return }
            // Live events that the replay already covered are skipped.
            let covered = self.since() ?? .distantPast
            for (date, event) in self.pending where date > covered { self.onEvent?(event, date, false) }
            self.pending = []
            self.catchingUp = false
            self.onCaughtUp?()
            if self.stream != nil { self.onHealth?(status == 0 ? .ok : .unavailable) }
        })
    }

    func stop() { stream?.terminationHandler = nil; stream?.terminate() }

    private func run(_ arguments: [String], onEvent: @escaping (Date, CameraEvent) -> Void,
                     onExit: @escaping (Int32) -> Void) -> Process? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            DispatchQueue.main.async { onExit(-1) }
            return nil
        }
        Thread.detachNewThread {
            let parser = LogParser()
            var buffer = Data()
            while case let chunk = pipe.fileHandleForReading.availableData, !chunk.isEmpty {
                buffer.append(chunk)
                var start = buffer.startIndex
                while let newline = buffer[start...].firstIndex(of: 10) {
                    if let (date, event) = parser.parse(line: Data(buffer[start..<newline])) {
                        DispatchQueue.main.async { onEvent(date, event) }
                    }
                    start = buffer.index(after: newline)
                }
                buffer = Data(buffer[start...])
            }
            process.waitUntilExit()
            DispatchQueue.main.async { onExit(process.terminationStatus) }
        }
        return process
    }
}
