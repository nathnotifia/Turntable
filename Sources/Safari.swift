import AppKit
import Carbon
import Darwin

struct Playlist: Codable, Hashable {
    let name, detail: String
    var playlistID: String? = nil
}

struct SaveReceipt: Decodable {
    let ticket, status: String
}

struct MusicMatch: Decodable, Identifiable, Hashable {
    let id, name, artist: String
    var duration: String? = nil
}

struct PlaylistSource: Codable, Equatable {
    let name, playlistID, video, entry, scope, track: String
}

struct TrackItem: Codable, Identifiable, Equatable {
    let id, name, artist: String
    let duration, art: String?
    var video, entry: String?
}

struct Song: Decodable {
    let title, artist, art, track: String
    let playing, liked, disliked: Bool
    let phase, error: String?
    let rows: [Playlist]?
    let position, duration, speed: Double?
    let receipt: SaveReceipt?
    var scope: String? = nil
    var results: [MusicMatch]? = nil
    var likeOff: Bool? = nil
    var suggestions: [String]? = nil
    var collections: Collections? = nil
    var libraryIDs: [String]?
    var listID: String?
    var songs: [TrackItem]? = nil
    var queueEnded: Bool? = nil
    var more: Bool? = nil
    var source: PlaylistSource? = nil
}

struct Request: Encodable {
    var cmd: String
    let track: String
    var scope, playlistID: String?
    var query, resultID: String?
    var seconds: Double?
    var ticket: String?
    var source: PlaylistSource?
    var index, count: Int?
    var name, detail: String?
}

// Keep Apple events on the helper's main thread. A stalled tab or permission sheet
// must never block dragging, hiding or quitting the floating panel.
enum SafariHelper {
    static func run(test: Bool, echo: Bool = false) {
        var error: NSDictionary?
        guard let url = Bundle.main.url(forResource: "Safari", withExtension: "scpt"),
              let script = NSAppleScript(contentsOf: url, error: &error),
              let jsURL = Bundle.main.url(forResource: "player", withExtension: "js"),
              let js = try? String(contentsOf: jsURL, encoding: .utf8) else { exit(2) }

        func call(_ probe: String, _ action: String) -> String {
            let evt = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite),
                eventID: AEEventID(kASSubroutineEvent), targetDescriptor: nil,
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            evt.setParam(NSAppleEventDescriptor(string: "fetchplayer"), forKeyword: AEKeyword(keyASSubroutineName))
            let args = NSAppleEventDescriptor.list()
            args.insert(NSAppleEventDescriptor(string: probe), at: 1)
            args.insert(NSAppleEventDescriptor(string: action), at: 2)
            evt.setParam(args, forKeyword: AEKeyword(keyDirectObject))
            var failure: NSDictionary?
            let result = script.executeAppleEvent(evt, error: &failure)
            if let failure {
                let code = failure[NSAppleScript.errorNumber] as? Int ?? 0
                let message = (failure[NSAppleScript.errorMessage] as? String ?? "").lowercased()
                if code == -1712 { return "timeout" }
                if code == -1743 || code == -1744 { return "permission" }
                if message.contains("javascript") || code == 8 { return "javascript" }
                return "safariError \(code)"
            }
            return result.stringValue ?? "idle"
        }
        if test {
            let value = call("test", "café 🎵")
            print("AppleScript bridge:", value)
            guard value == "café 🎵" else { exit(1) }
            do { try Safari.testTransport() }
            catch { print("Helper test failed:", error); exit(1) }
            exit(0)
        }
        let probe = js.replacingOccurrences(of: "__REQUEST__", with: "null")
        while let input = readLine() {
            autoreleasepool {
                let action = input == "read" ? "" : input == "focus" ? "focus" :
                    js.replacingOccurrences(of: "__REQUEST__", with: input)
                if echo && input == "stall" { Thread.sleep(forTimeInterval: 3) }
                let result = echo ? call("test", input) : call(probe, action)
                FileHandle.standardOutput.write(Data((result + "\n").utf8))
            }
        }
    }
}

final class Safari {
    private let queue = DispatchQueue(label: "Turntable.Safari")
    private var helper: Process?
    private var input, output: FileHandle?

    private enum LinkError: Error { case closed, timeout, badReply }
    private let echo: Bool
    init(echo: Bool = false) { self.echo = echo }

    private func stopHelper() {
        try? input?.close()
        try? output?.close()
        if let helper, helper.isRunning { helper.terminate() }
        input = nil
        output = nil
        helper = nil
    }

    // Never replay a timed-out request. It may already have changed the song.
    private func send(_ command: String, timeout: TimeInterval = 12) throws -> String {
        do { return try exchange(command, timeout: timeout) }
        catch {
            stopHelper()
            throw error
        }
    }

    private func exchange(_ command: String, timeout: TimeInterval) throws -> String {
        if helper?.isRunning != true {
            let child = Process(), stdin = Pipe(), stdout = Pipe()
            child.executableURL = Bundle.main.executableURL
            child.arguments = [echo ? "--test-helper" : "--safari"]
            child.standardInput = stdin
            child.standardOutput = stdout
            try child.run()
            helper = child
            input = stdin.fileHandleForWriting
            output = stdout.fileHandleForReading
        }
        guard let input, let output else { throw LinkError.closed }
        try input.write(contentsOf: Data((command + "\n").utf8))

        // Foundation may wait for the entire requested count on a persistent pipe.
        // poll + read returns as soon as bytes arrive, without waiting for EOF.
        var fd = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var buffer = [UInt8](repeating: 0, count: 8192)
        var line = Data()
        while line.count < 4 * 1024 * 1024 {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            guard left > 0 else { throw LinkError.timeout }
            let ready = poll(&fd, 1, Int32(ceil(left * 1000)))
            if ready == 0 { throw LinkError.timeout }
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { throw LinkError.closed }
            let count = Darwin.read(fd.fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw LinkError.closed }
            line.append(contentsOf: buffer.prefix(count))
            if line.last == 10 { return String(decoding: line.dropLast(), as: UTF8.self) }
        }
        throw LinkError.badReply
    }

    static func testTransport() throws {
        let link = Safari(echo: true)
        defer { link.stopHelper() }
        for sample in ["idle", "noTab", "café 🎵", String(repeating: "🎶", count: 18000), "ready"] {
            guard try link.send(sample, timeout: 3) == sample else { throw LinkError.badReply }
        }
        do {
            _ = try link.send("stall", timeout: 0.15)
            throw LinkError.badReply
        } catch LinkError.timeout {}
        guard try link.send("recovered", timeout: 3) == "recovered" else { throw LinkError.badReply }
        print("Persistent helper passed short, Unicode, multi-chunk, timeout and recovery tests")
    }

    func query(_ request: Request?, completion: @escaping (String) -> Void) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty else {
            completion("noTab")
            return
        }
        var command = "read"
        if let request, let data = try? JSONEncoder().encode(request) {
            command = request.cmd == "focus" ? "focus" : String(decoding: data, as: UTF8.self)
        }
        let line = command
        queue.async {
            let result: String
            do { result = try self.send(line) }
            catch LinkError.timeout { result = "timeout" }
            catch { result = "bridgeError" }
            DispatchQueue.main.async { completion(result) }
        }
    }
}
