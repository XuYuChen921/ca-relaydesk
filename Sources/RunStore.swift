import AppKit
import Foundation
import SwiftUI

struct ChatChoice: Identifiable, Equatable {
    let id: String
    let name: String
}

struct ToolInfo {
    var path = ""
    var version = ""
    var ok = false

    init(_ value: [String: Any] = [:]) {
        path = value["path"] as? String ?? ""
        version = value["version"] as? String ?? ""
        ok = value["ok"] as? Bool ?? false
    }
}

struct RecordItem: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    let role: String
    let title: String
    let body: String
    let round: Int
}

struct RunRecord: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var project: String
    var goal: String
    var thread: String
    var limit: Int
    var round = 0
    var status = "running"
    var title = "正在连接"
    var detail = ""
    var role = "system"
    var items: [RecordItem] = []
}

private final class WorkerChannel {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let errors = Pipe()

    init(request: [String: Any], onEvent: @escaping ([String: Any]) -> Void,
         onExit: @escaping (String) -> Void) throws {
        guard let script = Bundle.main.url(forResource: "relay", withExtension: "py") else {
            throw NSError(domain: "Relay", code: 1, userInfo: [NSLocalizedDescriptionKey: "应用缺少执行组件。"])
        }
        // 使用系统自带命令行工具的 Python，执行进程与界面各自处理自己的工作。
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-I", "-B", "-u", script.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let payload = try JSONSerialization.data(withJSONObject: request) + Data([10])
        try process.run()
        do {
            try input.fileHandleForWriting.write(contentsOf: payload)
        } catch {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            throw error
        }
        let outHandle = output.fileHandleForReading
        let errHandle = errors.fileHandleForReading
        let process = self.process
        let inputHandle = input.fileHandleForWriting
        let errorText = ErrorTail()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            while true {
                let data = errHandle.availableData
                if data.isEmpty { break }
                errorText.add(data)
            }
            group.leave()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var buffer = Data()
            while true {
                let data = outHandle.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let split = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<split])
                    buffer.removeSubrange(...split)
                    if let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        DispatchQueue.main.async { onEvent(event) }
                    }
                }
            }
            process.waitUntilExit()
            group.wait()
            try? inputHandle.close()
            let diagnostic = errorText.text
            DispatchQueue.main.async { onExit(diagnostic) }
        }
    }

    func stop() {
        try? input.fileHandleForWriting.write(contentsOf: Data("{\"op\":\"stop\"}\n".utf8))
    }
}

private final class ErrorTail {
    private let lock = NSLock()
    private var bytes = Data()
    func add(_ data: Data) {
        lock.lock(); defer { lock.unlock() }
        bytes.append(data)
        if bytes.count > 2500 { bytes = Data(bytes.suffix(2500)) }
    }
    var text: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum DeskPage: Equatable {
    case home, compose, history
    case record(UUID)
}

final class RunStore: ObservableObject {
    @Published var page: DeskPage = .home
    @Published var project = ""
    @Published var goal = ""
    @Published var selectedThread = ""
    @Published var limit = 3
    @Published var chats: [ChatChoice] = []
    @Published var listing = false
    @Published var chatIssue = ""
    @Published var codex = ToolInfo()
    @Published var gemini = ToolInfo()
    @Published var probing = false
    @Published var toolIssue = ""
    @Published var info = ""
    @Published var running = false
    @Published var stopping = false
    @Published var activity = ""
    @Published var current: RunRecord?
    @Published var history: [RunRecord] = []

    private var job: WorkerChannel?
    private var checker: WorkerChannel?
    private var lister: WorkerChannel?
    private var listingKey = UUID()
    private var jobKey = UUID()
    private var loaded = false
    private let base: URL
    private let selectDirectory: (URL?) -> URL?

    init(supportDirectory: URL? = nil, selectDirectory: ((URL?) -> URL?)? = nil) {
        self.selectDirectory = selectDirectory ?? Self.openDirectoryPanel
        base = supportDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("协作台", isDirectory: true)
    }
    var canStart: Bool {
        !running && !project.isEmpty && !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && goal.count <= 16000 && codex.ok && gemini.ok
    }
    var toolsReady: Bool { codex.ok && gemini.ok }

    func boot() {
        guard !loaded else { return }
        loaded = true
        loadHistory()
        probe()
    }

    func probe() {
        guard !probing else { return }
        probing = true; toolIssue = ""
        do {
            checker = try WorkerChannel(request: ["op": "probe"]) { [weak self] event in
                guard let self else { return }
                if event["event"] as? String == "tools" {
                    self.codex = ToolInfo(event["codex"] as? [String: Any] ?? [:])
                    self.gemini = ToolInfo(event["gemini"] as? [String: Any] ?? [:])
                    if !self.toolsReady { self.toolIssue = "需要支持 App Server 的 Codex 和支持非交互模式的 Antigravity CLI。" }
                } else if event["event"] as? String == "end" {
                    self.toolIssue = event["body"] as? String ?? "检测失败。"
                }
            } onExit: { [weak self] err in
                guard let self else { return }
                self.probing = false; self.checker = nil
                if !self.toolsReady && self.toolIssue.isEmpty {
                    self.toolIssue = err.isEmpty ? "未能启动系统 Python 3。请检查 Mac 命令行工具。" : err
                }
            }
        } catch {
            probing = false; toolIssue = error.localizedDescription
        }
    }

    private static func openDirectoryPanel(_ startingDirectory: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "选择要修改的项目文件夹"
        panel.prompt = "选择项目"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = startingDirectory
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseProject(fresh: Bool = false) {
        guard !running else { return }
        let start = project.isEmpty ? nil : URL(fileURLWithPath: project).deletingLastPathComponent()
        guard let url = selectDirectory(start) else { return }
        if fresh && url.resolvingSymlinksInPath().standardizedFileURL.path != project {
            goal = ""
            limit = 3
        }
        setProject(url)
    }

    func setProject(_ url: URL) {
        let next = url.resolvingSymlinksInPath().standardizedFileURL.path
        if next != project {
            selectedThread = ""
            chats = []
        }
        project = next
        page = .compose
        info = ""
        reloadChats()
    }

    func reloadChats() {
        guard !project.isEmpty else { return }
        let key = UUID()
        listingKey = key; listing = true; chatIssue = ""
        let query = project
        do {
            lister = try WorkerChannel(request: ["op": "list", "project": query]) { [weak self] event in
                guard let self, self.listingKey == key else { return }
                if event["event"] as? String == "chats" {
                    self.chats = (event["items"] as? [[String: Any]] ?? []).compactMap {
                        guard let id = $0["id"] as? String else { return nil }
                        return ChatChoice(id: id, name: $0["name"] as? String ?? id)
                    }
                } else if event["event"] as? String == "end" { self.chatIssue = event["body"] as? String ?? "聊天读取失败。" }
            } onExit: { [weak self] err in
                guard let self, self.listingKey == key else { return }
                self.listing = false; self.lister = nil
                if !err.isEmpty && self.chatIssue.isEmpty { self.chatIssue = String(err.prefix(320)) }
            }
        } catch { listing = false; chatIssue = error.localizedDescription }
    }

    func start() {
        guard canStart else { return }
        let prompt = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        launch(RunRecord(project: project, goal: prompt, thread: selectedThread, limit: limit), example: false)
    }

    private func launch(_ record: RunRecord, example: Bool) {
        guard !running else { return }
        current = record
        page = .record(record.id)
        running = true
        stopping = false
        activity = ""
        info = ""
        let key = UUID()
        jobKey = key
        save()
        do {
            job = try WorkerChannel(request: ["op":"run", "project":record.project, "goal":record.goal, "thread":record.thread, "limit":record.limit, "verifySample":example]) { [weak self] event in
                guard let self, self.jobKey == key else { return }
                self.receive(event, updateDraftThread: !example)
            } onExit: { [weak self] diagnostic in
                guard let self, self.jobKey == key else { return }
                if self.current?.status == "running" || self.current?.status == "stopping" {
                    self.finish("failed", "执行进程已退出", diagnostic.isEmpty ? "连接提前关闭。请检查项目中的实际改动，再决定是否重试。" : diagnostic)
                }
                self.running = false; self.stopping = false; self.job = nil; self.activity = ""
                if self.project == record.project { self.reloadChats() }
            }
        } catch {
            finish("failed","无法启动协作",error.localizedDescription)
            running = false
        }
    }

    private func receive(_ event: [String: Any], updateDraftThread: Bool) {
        guard current != nil, let kind = event["event"] as? String else { return }
        let n = event["round"] as? Int
        switch kind {
        case "stage":
            current?.round = n ?? 0
            current?.role = event["role"] as? String ?? "system"
            current?.title = event["title"] as? String ?? ""
            activity = ""
        case "activity":
            activity = event["detail"] as? String ?? ""
            return
        case "entry":
            let item = RecordItem(role: event["role"] as? String ?? "system", title: event["title"] as? String ?? "",
                                  body: event["body"] as? String ?? "", round: n ?? 0)
            current?.items.append(item)
        case "session":
            if let id = event["id"] as? String {
                current?.thread = id
                if updateDraftThread { selectedThread = id }
            }
        case "end":
            if let n { current?.round = n }
            finish(event["status"] as? String ?? "failed",event["title"] as? String ?? "已结束",event["body"] as? String ?? "")
            return
        default: return
        }
        save()
    }

    private func finish(_ status: String, _ title: String, _ detail: String) {
        current?.status = status; current?.title = title; current?.detail = detail; activity = ""
        save()
    }

    func stop() {
        guard running, !stopping, current?.status == "running" else { return }
        stopping = true; current?.status = "stopping"; current?.title = "正在停止"; save()
        job?.stop()
    }

    func willQuit() { job?.stop() }

    func example() {
        guard !running, toolsReady else { return }
        do {
            let root = base.appendingPathComponent("试用项目", isDirectory: true)
                .appendingPathComponent("接力试用-" + UUID().uuidString.prefix(8), isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try "DRAFT\n".write(to: root.appendingPathComponent("message.txt"), atomically: true, encoding: .utf8)
            try "relay-sample-v1\n".write(to: root.appendingPathComponent(".relay-example"), atomically: true, encoding: .utf8)
            let check = """
            from pathlib import Path
            import sys

            # 逐字节检查目标文本，确保换行也正确。
            passed = Path(__file__).with_name("message.txt").read_bytes() == b"READY\\n"
            print("PASS" if passed else "FAIL")
            sys.exit(0 if passed else 1)
            """
            try (check + "\n").write(to: root.appendingPathComponent("verify.py"), atomically: true, encoding: .utf8)
            let prompt = "把 message.txt 的内容从 DRAFT 改为 READY，保留末尾一个换行。运行 /usr/bin/python3 verify.py 验证，不修改校验脚本。"
            launch(RunRecord(project: root.resolvingSymlinksInPath().path, goal: prompt, thread: "", limit: 2), example: true)
        } catch { info = "示例创建失败。\n" + error.localizedDescription }
    }

    func record(_ id: UUID) -> RunRecord? {
        if current?.id == id { return current }
        return history.first { $0.id == id }
    }

    func selectHistory(_ record: RunRecord) {
        page = .record(record.id)
    }

    func continueFrom(_ record: RunRecord) {
        guard !running else { return }
        project = record.project
        selectedThread = record.thread
        goal = record.status == "success" ? "" : record.goal
        limit = record.limit
        chats = []
        info = ""
        page = .compose
        reloadChats()
    }

    func clearForm() {
        guard !running else { return }
        goal = ""
        selectedThread = ""
        info = ""
        limit = 3
        page = .compose
    }

    func showFolder(_ path: String) {
        guard !path.isEmpty else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    private var recordsURL: URL { base.appendingPathComponent("运行记录", isDirectory: true) }

    private func loadHistory() {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: recordsURL, includingPropertiesForKeys: [.contentModificationDateKey],
                                                options: [.skipsHiddenFiles])) ?? []
        let latest = urls.filter { $0.pathExtension == "json" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }.prefix(35)
        history = latest.compactMap { url in
            guard let data = try? Data(contentsOf: url), var r = try? JSONDecoder().decode(RunRecord.self, from: data) else { return nil }
            if ["running","stopping"].contains(r.status) {
                r.status = "stopped"; r.title = "上次运行已中断"; r.detail = "应用已关闭，请在项目中核对上次的改动。"
            }
            return r
        }.sorted { $0.date > $1.date }
    }

    private func save() {
        guard let r = current else { return }
        do {
            try FileManager.default.createDirectory(at: recordsURL, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(r)
            try data.write(to: recordsURL.appendingPathComponent(r.id.uuidString + ".json"), options: .atomic)
            history.removeAll { $0.id == r.id }; history.insert(r, at: 0)
        } catch { info = "本次运行记录保存失败。\n" + error.localizedDescription }
    }
}
