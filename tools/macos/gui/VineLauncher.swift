import AppKit
import Foundation
import SwiftUI

// MARK: - Persistence & Hardware Probe

struct LauncherConfig: Codable {
    var repoRoot: String
    var executablePath: String
    var preset: String
    var hostBackend: String
    var consoleProfile: String
    var outputResolution: String
    var upscalerMode: String
    var skipIntroMovies: Bool
    var muteAudio: Bool
    var benchmarkMode: Bool
}

struct SystemProfile {
    let chipName: String
    let memoryGB: Int
    let osVersion: String
    let recommendedPreset: String

    static func detect() -> SystemProfile {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var brandBuf = [CChar](repeating: 0, count: max(size, 1))
        if size > 0 {
            sysctlbyname("machdep.cpu.brand_string", &brandBuf, &size, nil, 0)
        }
        let chip = String(cString: brandBuf).trimmingCharacters(in: .whitespacesAndNewlines)

        var memBytes: UInt64 = 0
        var memSize = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &memBytes, &memSize, nil, 0)
        let memGB = Int((memBytes + (1 << 29)) >> 30)

        let os = ProcessInfo.processInfo.operatingSystemVersion
        let osStr = "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        let rec = memGB >= 48 ? "vine-m4max-metal" : "vine-m5-metal"

        return SystemProfile(
            chipName: chip.isEmpty ? "Apple Silicon" : chip,
            memoryGB: memGB,
            osVersion: osStr,
            recommendedPreset: rec
        )
    }
}

// MARK: - Runner ViewModel

@MainActor
final class LauncherModel: ObservableObject {
    @Published var repoRoot: String
    @Published var executablePath: String
    @Published var preset: String
    @Published var hostBackend: String
    @Published var consoleProfile: String
    @Published var outputResolution: String
    @Published var upscalerMode: String
    @Published var skipIntroMovies: Bool
    @Published var muteAudio: Bool
    @Published var benchmarkMode: Bool

    @Published var isRunning = false
    @Published var statusText = "Ready"
    @Published var liveFps = "--"
    @Published var shadersCompiled = 0
    @Published var archiveHits = 0
    @Published var logLines: [String] = []
    @Published var lastBenchSummary: String?

    let system = SystemProfile.detect()
    private var process: Process?
    private let configURL: URL

    let presets = [
        ("vine-m5-metal", "16 GB Tuned (Metal + MetalFX)"),
        ("vine-m4max-metal", "64–128 GB High-Mem (Metal + MetalFX)"),
        ("m5pro", "M5 Pro Baseline"),
        ("m1max", "M1 Max Baseline"),
        ("16gb", "16 GB Minimal"),
    ]

    let resolutions = ["1280x720", "1600x900", "1920x1080"]

    init() {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("VIne", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.configURL = appSupport.appendingPathComponent("launcher.json")

        let detectedRoot = LauncherModel.resolveDefaultRepoRoot()
        let sys = SystemProfile.detect()

        if let data = try? Data(contentsOf: configURL),
           let saved = try? JSONDecoder().decode(LauncherConfig.self, from: data)
        {
            self.repoRoot = saved.repoRoot.isEmpty ? detectedRoot : saved.repoRoot
            self.executablePath = saved.executablePath
            self.preset = saved.preset
            self.hostBackend = saved.hostBackend
            self.consoleProfile = saved.consoleProfile
            self.outputResolution = saved.outputResolution
            self.upscalerMode = saved.upscalerMode
            self.skipIntroMovies = saved.skipIntroMovies
            self.muteAudio = saved.muteAudio
            self.benchmarkMode = saved.benchmarkMode
        } else {
            self.repoRoot = detectedRoot
            self.executablePath = ""
            self.preset = sys.recommendedPreset
            self.hostBackend = "metal"
            self.consoleProfile = "series-s"
            self.outputResolution = "1280x720"
            self.upscalerMode = "metalfx"
            self.skipIntroMovies = true
            self.muteAudio = false
            self.benchmarkMode = false
        }
    }

    private static func resolveDefaultRepoRoot() -> String {
        let bundleURL = Bundle.main.bundleURL
        let candidate = bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("tools/macos/victory.sh").path) {
            return candidate.path
        }
        let cwd = FileManager.default.currentDirectoryPath
        if FileManager.default.fileExists(atPath: "\(cwd)/tools/macos/victory.sh") {
            return cwd
        }
        return NSHomeDirectory() + "/VIne"
    }

    func saveConfig() {
        let cfg = LauncherConfig(
            repoRoot: repoRoot,
            executablePath: executablePath,
            preset: preset,
            hostBackend: hostBackend,
            consoleProfile: consoleProfile,
            outputResolution: outputResolution,
            upscalerMode: upscalerMode,
            skipIntroMovies: skipIntroMovies,
            muteAudio: muteAudio,
            benchmarkMode: benchmarkMode
        )
        if let data = try? JSONEncoder().encode(cfg) {
            try? data.write(to: configURL)
        }
    }

    func pickExecutable() {
        let panel = NSOpenPanel()
        panel.title = "Select Win32 PE32+ Executable"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            executablePath = url.path
            saveConfig()
        }
    }

    func pickRepoRoot() {
        let panel = NSOpenPanel()
        panel.title = "Select VIne Repository Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            repoRoot = url.path
            saveConfig()
        }
    }

    func openArchiveFolder() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/victory/metal-archives")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    func runGpuCheck() {
        launchVictory(arguments: ["gpu-check"], modeLabel: "GPU Check")
    }

    func launchWorkload() {
        guard !executablePath.isEmpty else {
            statusText = "Select an executable first"
            appendLog("ERROR: No executable selected.")
            return
        }
        guard FileManager.default.fileExists(atPath: executablePath) else {
            statusText = "Executable not found"
            appendLog("ERROR: File not found at \(executablePath)")
            return
        }
        var args = ["run", "--console", consoleProfile, "--execute", executablePath]
        if benchmarkMode {
            args = ["run", "--console", consoleProfile, "--execute", executablePath]
        }
        launchVictory(arguments: args, modeLabel: benchmarkMode ? "Benchmarking" : "Running")
    }

    func stop() {
        process?.terminate()
        statusText = "Stopping..."
    }

    private func launchVictory(arguments: [String], modeLabel: String) {
        guard !isRunning else { return }
        let scriptPath = "\(repoRoot)/tools/macos/victory.sh"
        guard FileManager.default.fileExists(atPath: scriptPath) else {
            statusText = "Invalid VIne folder"
            appendLog("ERROR: Missing \(scriptPath)")
            return
        }

        saveConfig()
        logLines.removeAll()
        shadersCompiled = 0
        archiveHits = 0
        liveFps = "--"
        lastBenchSummary = nil
        isRunning = true
        statusText = modeLabel

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.currentDirectoryURL = URL(fileURLWithPath: repoRoot)
        proc.arguments = [scriptPath] + arguments

        var env = ProcessInfo.processInfo.environment
        let rustupPath = "/opt/homebrew/opt/rustup/bin"
        let currentPath = env["PATH"] ?? "/usr/bin:/bin"
        if !currentPath.contains(rustupPath) {
            env["PATH"] = "\(rustupPath):\(currentPath)"
        }
        env["VICTORY_SET"] = preset
        env["VICTORY_HOST"] = hostBackend
        env["VICTORY_OUTPUT"] = outputResolution
        switch upscalerMode {
        case "metalfx":
            env["VICTORY_UPSCALER"] = "7"
            env["VICTORY_METALFX"] = "temporal"
        case "builtin":
            env["VICTORY_UPSCALER"] = "6"
            env.removeValue(forKey: "VICTORY_METALFX")
        default:
            env.removeValue(forKey: "VICTORY_UPSCALER")
            env.removeValue(forKey: "VICTORY_METALFX")
        }
        if skipIntroMovies {
            env["VICTORY_SKIP_BINK"] = "1"
        }
        if muteAudio {
            env["VICTORY_SILENT_AUDIO"] = "1"
        }
        let benchOut = NSHomeDirectory() + "/Desktop/vine-bench.json"
        if benchmarkMode {
            env["VICTORY_KEYS"] = "2-300/1:Enter"
            env["VICTORY_INPUT_REPLAY"] = "tools/macos/bench/stand-still.json"
            env["VICTORY_BENCH_WARMUP"] = "180"
            env["VICTORY_BENCH_EXIT_FRAMES"] = "60"
            env["VICTORY_BENCH_OUT"] = benchOut
        }
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in
                self?.ingestOutput(chunk)
            }
        }

        proc.terminationHandler = { [weak self] p in
            pipe.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor in
                guard let self else { return }
                self.isRunning = false
                self.process = nil
                self.statusText = p.terminationStatus == 0 ? "Finished (exit 0)" : "Exited (\(p.terminationStatus))"
                if self.benchmarkMode,
                   let data = try? Data(contentsOf: URL(fileURLWithPath: benchOut)),
                   let text = String(data: data, encoding: .utf8)
                {
                    self.lastBenchSummary = text
                }
            }
        }

        do {
            try proc.run()
            self.process = proc
        } catch {
            isRunning = false
            statusText = "Launch Failed"
            appendLog("ERROR: \(error.localizedDescription)")
        }
    }

    private func ingestOutput(_ chunk: String) {
        for raw in chunk.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(raw)
            appendLog(line)
            if line.contains("cached=false") {
                shadersCompiled += 1
            } else if line.contains("cached=true") {
                archiveHits += 1
            }
            if let range = line.range(of: #"([0-9]+\.[0-9]+) fps,"#, options: .regularExpression) {
                let token = line[range].replacingOccurrences(of: " fps,", with: "")
                liveFps = token
            }
        }
    }

    private func appendLog(_ line: String) {
        logLines.append(line)
        if logLines.count > 400 {
            logLines.removeFirst(logLines.count - 400)
        }
    }
}

// MARK: - SwiftUI Dashboard

struct ContentView: View {
    @StateObject private var model = LauncherModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    pathsCard
                    presetsCard
                    telemetryCard
                    if let bench = model.lastBenchSummary {
                        benchResultCard(bench)
                    }
                    logCard
                }
                .padding(18)
            }
        }
        .frame(minWidth: 780, minHeight: 620)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerBar: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 40, height: 40)
                Text("VN")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("VIne Launcher")
                        .font(.title3.bold())
                    Text(model.statusText)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(model.isRunning ? Color.green.opacity(0.2) : Color.secondary.opacity(0.16))
                        .foregroundStyle(model.isRunning ? .green : .secondary)
                        .clipShape(Capsule())
                }
                Text("\(model.system.chipName) · \(model.system.memoryGB) GB Unified · \(model.system.osVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("GPU Check") {
                model.runGpuCheck()
            }
            .disabled(model.isRunning)

            if model.isRunning {
                Button("Stop", role: .destructive) {
                    model.stop()
                }
                .keyboardShortcut(.escape, modifiers: [])
            } else {
                Button(model.benchmarkMode ? "Run Benchmark" : "Launch") {
                    model.launchWorkload()
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var pathsCard: some View {
        GroupBox("Target & Repository") {
            VStack(spacing: 10) {
                HStack {
                    Text("Executable")
                        .frame(width: 90, alignment: .leading)
                        .foregroundStyle(.secondary)
                    TextField("Select your x86-64 Win32 executable...", text: $model.executablePath)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose…") { model.pickExecutable() }
                }
                HStack {
                    Text("VIne Root")
                        .frame(width: 90, alignment: .leading)
                        .foregroundStyle(.secondary)
                    TextField("VIne repository root", text: $model.repoRoot)
                        .textFieldStyle(.roundedBorder)
                    Button("Folder…") { model.pickRepoRoot() }
                }
            }
            .padding(6)
        }
    }

    private var presetsCard: some View {
        GroupBox("Graphics & Runtime Configuration") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Picker("Preset", selection: $model.preset) {
                        ForEach(model.presets, id: \.0) { id, label in
                            Text("\(id) — \(label)").tag(id)
                        }
                    }
                    Button("Recommended (\(model.system.recommendedPreset))") {
                        model.preset = model.system.recommendedPreset
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 16) {
                    Picker("Host", selection: $model.hostBackend) {
                        Text("metal (victory-d3d12)").tag("metal")
                        Text("d3d12 (D3DMetal)").tag("d3d12")
                    }
                    .pickerStyle(.segmented)

                    Picker("Profile", selection: $model.consoleProfile) {
                        Text("Series S").tag("series-s")
                        Text("Series X").tag("series-x")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }

                HStack(spacing: 16) {
                    Picker("Resolution", selection: $model.outputResolution) {
                        ForEach(model.resolutions, id: \.self) { res in
                            Text(res).tag(res)
                        }
                    }
                    .frame(width: 210)

                    Picker("Upscaler", selection: $model.upscalerMode) {
                        Text("MetalFX Temporal (7)").tag("metalfx")
                        Text("Built-in (6)").tag("builtin")
                        Text("Default").tag("default")
                    }
                }

                HStack(spacing: 20) {
                    Toggle("Skip Intro Movies", isOn: $model.skipIntroMovies)
                    Toggle("Mute Audio", isOn: $model.muteAudio)
                    Toggle("Benchmark Mode (180/60)", isOn: $model.benchmarkMode)
                    Spacer()
                    Button("Open Metal Archives") {
                        model.openArchiveFolder()
                    }
                    .controlSize(.small)
                }
            }
            .padding(6)
        }
    }

    private var telemetryCard: some View {
        HStack(spacing: 12) {
            metricTile(title: "Live FPS", value: model.liveFps, accent: .cyan)
            metricTile(title: "Shaders Compiled", value: "\(model.shadersCompiled)", accent: .orange)
            metricTile(title: "Cache Hits", value: "\(model.archiveHits)", accent: .green)
            metricTile(title: "Host Memory", value: "\(model.system.memoryGB) GB", accent: .blue)
        }
    }

    private func metricTile(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func benchResultCard(_ json: String) -> some View {
        GroupBox("Benchmark Output (~/Desktop/vine-bench.json)") {
            ScrollView(.horizontal) {
                Text(json)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(6)
            }
        }
    }

    private var logCard: some View {
        GroupBox("Runtime Log") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.logLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(6)
            }
            .frame(minHeight: 200, maxHeight: 280)
        }
    }
}

@main
struct VineLauncherApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentMinSize)
    }
}
