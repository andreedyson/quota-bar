import Foundation

/// Runs a command line tool off the main thread.
enum Command {
    struct Output: Sendable { var status: Int32; var output: String; var error: String }

    /// With `until`, input stays open and the tool is stopped as soon as a matching line arrives.
    static func run(
        _ path: String, _ arguments: [String], environment: [String: String]? = nil, input: String? = nil,
        timeout: TimeInterval? = nil, until: (@Sendable (String) -> Bool)? = nil
    ) async -> Output {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process(), out = Pipe(), err = Pipe(), stdin = Pipe()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                if let environment {
                    process.environment = environment
                    // A neutral folder, so no project settings are picked up.
                    process.currentDirectoryURL = FileManager.default.temporaryDirectory
                }
                process.standardOutput = out
                process.standardInput = input == nil ? FileHandle.nullDevice : stdin
                // Only the admin prompt needs the error text; chatty tools could fill the pipe.
                process.standardError = timeout == nil ? err : FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(returning: Output(status: -1, output: "", error: "\(error)"))
                    return
                }
                let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                if let timeout { DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer) }
                if let input { try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }

                var data = Data(), matched: String?
                let reader = out.fileHandleForReading
                reading: while case let chunk = reader.availableData, !chunk.isEmpty {
                    data.append(chunk)
                    guard let until else { continue }
                    while let newline = data.firstIndex(of: 0x0A) {
                        let line = String(decoding: data[data.startIndex..<newline], as: UTF8.self)
                        data.removeSubrange(data.startIndex...newline)
                        if until(line) {
                            matched = line
                            process.terminate()
                            break reading
                        }
                    }
                }
                let error = timeout == nil ? err.fileHandleForReading.readDataToEndOfFile() : Data()
                process.waitUntilExit()
                killer.cancel()
                continuation.resume(returning: Output(
                    status: matched != nil ? 0 : process.terminationStatus,
                    output: matched ?? String(decoding: data, as: UTF8.self),
                    error: String(decoding: error, as: UTF8.self)))
            }
        }
    }
}
