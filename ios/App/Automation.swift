import Foundation
import os

/// Runs nobody sits at, for measuring on a phone (docs/ios-app.md). Only launch
/// arguments switch any of it on, and only a computer the phone trusts can give those:
///
///   -log <name>              write what happens to Documents/<name>.log
///   -play <title>            start this game from the library
///   -seconds <n> -rounds <n> go back to the library after n seconds of play, and play again
///   -go-on                   carry on by itself when the app comes back to the front
///   -add <file> [-cancel-at <0..1>]   add a disc image from the app's temporary folder
///   -delete <title>          and delete this one
///   -volume <0..1>  -option key=value  -env NAME=value   for the core
@MainActor
enum Automation {
    struct Run {
        var log = "run", title: String?, seconds = 0.0, rounds = 1, goOn = false
        var add: String?, cancelAt: Double?, delete: String?
        var volume = 1.0, options: [String] = [], env: [String: String] = [:]
    }

    static let run: Run? = {
        var arguments = Array(CommandLine.arguments.dropFirst()).makeIterator(), run = Run(), isAsked = false
        while let argument = arguments.next() {
            switch argument {
            case "-log": run.log = arguments.next() ?? run.log; isAsked = true
            case "-play": run.title = arguments.next(); isAsked = true
            case "-seconds": run.seconds = Double(arguments.next() ?? "") ?? 0
            case "-rounds": run.rounds = Int(arguments.next() ?? "") ?? 1
            case "-go-on": run.goOn = true
            case "-add": run.add = arguments.next(); isAsked = true
            case "-cancel-at": run.cancelAt = Double(arguments.next() ?? "")
            case "-delete": run.delete = arguments.next(); isAsked = true
            case "-volume": run.volume = Double(arguments.next() ?? "") ?? 1
            case "-option": run.options.append(arguments.next() ?? "")
            case "-env":
                let pair = (arguments.next() ?? "").split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 { run.env[pair[0]] = pair[1] }
            default: break
            }
        }
        return isAsked ? run : nil
    }()

    private static let began = Date()
    private static let file: FileHandle? = {
        guard let run else { return nil }
        let url = URL.documentsDirectory.appending(path: run.log + ".log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    static func note(_ kind: String, _ text: @autoclosure () -> String) {
        guard run != nil else { return }
        try? file?.write(contentsOf: Data(String(format: "%8.2f %@: %@\n", Date().timeIntervalSince(began), kind, text()).utf8))
    }

    /// What this app itself holds in memory, not counting WebKit's processes.
    private static var footprint: UInt64 {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return result == KERN_SUCCESS ? info.phys_footprint >> 20 : 0
    }

    static func perform(_ state: AppState) async {
        guard let run else { return }
        let pause: (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) }
        Task {
            while true {
                note("use", "app \(footprint) MB, free for it \(os_proc_available_memory() >> 20) MB, heat \(ProcessInfo.processInfo.thermalState.rawValue) of 3")
                await pause(5)
            }
        }
        if let name = run.add {
            state.library.add(URL.temporaryDirectory.appending(path: name))
            let start = Date(); var most = footprint
            while let adding = state.library.adding {
                if let at = run.cancelAt, adding.done >= at { note("app", "cancelling at \(adding.done)"); state.library.cancelAdding() }
                most = max(most, footprint)
                await pause(0.02)
            }
            let left = (try? FileManager.default.contentsOfDirectory(atPath: URL.temporaryDirectory.appending(path: "adding").path)) ?? []
            note("app", String(format: "%.1f s, app at most %d MB", Date().timeIntervalSince(start), most))
            note("app", "library: \(state.library.games.map(\.title)), partial files \(left.count), message: \(state.library.message ?? "none")")
        }
        if let title = run.delete, let game = state.library.games.first(where: { $0.title == title }) {
            state.library.delete(game)
            note("app", "deleted \(title), library: \(state.library.games.map(\.title))")
        }
        guard let title = run.title else { return }
        for round in 1...max(run.rounds, 1) {
            await pause(round == 1 ? 1 : 5)
            guard let game = state.library.games.first(where: { $0.title == title }) else { note("app", "no game \(title)"); return }
            note("app", "round \(round)")
            state.play(game)
            guard let session = state.session else { note("app", "not started: \(state.library.message ?? "")"); return }
            var played = 0.0
            while state.session === session, run.seconds == 0 || played < run.seconds {
                await pause(0.5)
                if session.phase == .running { played += 0.5 }
                if run.goOn, session.phase == .paused { session.resume() }
            }
            if state.session === session { session.leaveGame() }
            while state.session != nil { await pause(0.1) }
            note("app", "in the library, message: \(state.library.message ?? "none")")
        }
    }
}
