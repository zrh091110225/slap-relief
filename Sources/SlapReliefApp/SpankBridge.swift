import Foundation

struct SpankLaunchConfiguration {
    let executablePath: String
    let silentAudioPath: String
    let minimumAmplitude: Double
    let cooldownMilliseconds: Int
    let useFastPreset: Bool
}

final class SpankBridge: @unchecked Sendable {
    var onStateChange: ((MonitorState, String) -> Void)?
    var onEvent: ((SpankBridgeMessage) -> Void)?

    private let queue = DispatchQueue(label: "SlapRelief.SpankBridge")
    private var readOffset: UInt64 = 0
    private var partialData = Data()
    private var timer: DispatchSourceTimer?
    private var startupTimeout: DispatchWorkItem?
    private var currentState: MonitorState = .idle

    private lazy var workingDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SlapRelief", isDirectory: true)
    }()

    private var eventsURL: URL { workingDirectory.appendingPathComponent("events.ndjson") }
    private var errorsURL: URL { workingDirectory.appendingPathComponent("spank.err.log") }
    private var pidURL: URL { workingDirectory.appendingPathComponent("spank.pid") }

    func start(configuration: SpankLaunchConfiguration) {
        queue.async {
            self.performStop(requiresAdmin: true, updateIdleState: false)

            do {
                try self.prepareWorkingFiles()
            } catch {
                self.updateState(.failed(error.localizedDescription), message: "无法创建运行目录：\(error.localizedDescription)")
                return
            }

            self.updateState(.requestingPermission, message: "正在请求管理员权限以启动拍打监听…")

            let command = self.launchCommand(configuration: configuration)
            let script = "do shell script \(self.appleScriptQuoted(command)) with administrator privileges"

            self.runAppleScript(script) { result in
                self.queue.async {
                    switch result {
                    case .success:
                        self.updateState(.starting, message: "拍打监听进程已启动，等待传感器就绪…")
                        self.beginTailingEvents()
                        self.scheduleStartupTimeout()
                    case .failure(let error):
                        self.updateState(.failed(error.localizedDescription), message: "启动 spank 失败：\(error.localizedDescription)")
                    }
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.performStop(requiresAdmin: true, updateIdleState: true)
        }
    }

    private func performStop(requiresAdmin: Bool, updateIdleState: Bool) {
        timer?.cancel()
        timer = nil
        startupTimeout?.cancel()
        startupTimeout = nil
        readOffset = 0
        partialData.removeAll()

        if let pid = try? String(contentsOf: pidURL).trimmingCharacters(in: .whitespacesAndNewlines),
           !pid.isEmpty {
            let stopCommand = "kill \(pid) >/dev/null 2>&1 || true; rm -f \(shellQuoted(pidURL.path))"
            let script: String
            if requiresAdmin {
                script = "do shell script \(appleScriptQuoted(stopCommand)) with administrator privileges"
            } else {
                script = "do shell script \(appleScriptQuoted(stopCommand))"
            }
            runAppleScript(script) { _ in }
        }

        if updateIdleState {
            updateState(.idle, message: "拍打监听已停止。")
        }
    }

    private func prepareWorkingFiles() throws {
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        try Data().write(to: eventsURL, options: .atomic)
        try Data().write(to: errorsURL, options: .atomic)
        try Data().write(to: pidURL, options: .atomic)
    }

    private func launchCommand(configuration: SpankLaunchConfiguration) -> String {
        var components = [
            shellQuoted(configuration.executablePath),
            "--stdio",
            "--custom-files",
            shellQuoted(configuration.silentAudioPath),
            "--min-amplitude",
            String(format: "%.3f", configuration.minimumAmplitude),
            "--cooldown",
            "\(configuration.cooldownMilliseconds)",
        ]

        if configuration.useFastPreset {
            components.append("--fast")
        }

        let runPart = components.joined(separator: " ")
        let backgroundCommand = [
            "setopt monitor",
            "\(runPart) >> \(shellQuoted(eventsURL.path)) 2>> \(shellQuoted(errorsURL.path)) < /dev/null &",
            "pid=$!",
            "disown $pid >/dev/null 2>&1 || true",
            "print -r -- $pid > \(shellQuoted(pidURL.path))",
        ].joined(separator: "; ")

        return "/bin/zsh -lc \(shellQuoted(backgroundCommand))"
    }

    private func beginTailingEvents() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(150), repeating: .milliseconds(150))
        timer.setEventHandler { [weak self] in
            self?.pollEventFile()
        }
        self.timer = timer
        timer.resume()
    }

    private func scheduleStartupTimeout() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.currentState != .ready else { return }

            let detail = (try? String(contentsOf: self.errorsURL))?.trimmingCharacters(in: .whitespacesAndNewlines)
            let message = detail?.isEmpty == false ? detail! : "未在预期时间内收到 ready 信号。"
            self.updateState(.failed(message), message: "spank 未进入 ready 状态：\(message)")
        }
        startupTimeout = work
        queue.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func pollEventFile() {
        guard let data = try? Data(contentsOf: eventsURL) else { return }

        if UInt64(data.count) < readOffset {
            readOffset = 0
            partialData.removeAll()
        }

        guard UInt64(data.count) > readOffset else { return }

        let start = Int(readOffset)
        let chunk = data.subdata(in: start..<data.count)
        readOffset = UInt64(data.count)
        partialData.append(chunk)

        while let newlineRange = partialData.range(of: Data([0x0A])) {
            let lineData = partialData.subdata(in: 0..<newlineRange.lowerBound)
            partialData.removeSubrange(0..<newlineRange.upperBound)

            guard let line = String(data: lineData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !line.isEmpty else {
                continue
            }

            process(line: line)
        }
    }

    private func process(line: String) {
        guard let data = line.data(using: .utf8),
              let message = try? JSONDecoder().decode(SpankBridgeMessage.self, from: data) else {
            return
        }

        if message.status == "ready" {
            startupTimeout?.cancel()
            updateState(.ready, message: "传感器已经就绪，可以开始拍打。")
        }

        if let error = message.error {
            updateState(.failed(error), message: error)
        }

        if message.amplitude != nil {
            DispatchQueue.main.async {
                self.onEvent?(message)
            }
        }
    }

    private func runAppleScript(_ script: String, completion: @escaping @Sendable (Result<String, Error>) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        process.terminationHandler = { process in
            let out = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

            if process.terminationStatus == 0 {
                completion(.success(out.trimmingCharacters(in: .whitespacesAndNewlines)))
            } else {
                let description = err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? out : err
                completion(.failure(NSError(domain: "SlapRelief.SpankBridge", code: Int(process.terminationStatus), userInfo: [
                    NSLocalizedDescriptionKey: description.trimmingCharacters(in: .whitespacesAndNewlines),
                ])))
            }
        }

        do {
            try process.run()
        } catch {
            completion(.failure(error))
        }
    }

    private func updateState(_ state: MonitorState, message: String) {
        currentState = state
        DispatchQueue.main.async {
            self.onStateChange?(state, message)
        }
    }

    private func shellQuoted(_ string: String) -> String {
        "'\(string.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private func appleScriptQuoted(_ string: String) -> String {
        let escaped = string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
