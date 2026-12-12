import Foundation
import Combine

/// 批量任务：一次喂多条 prompt，按并发数跑完
@MainActor
final class BatchRunner: ObservableObject {
    static let shared = BatchRunner()

    enum State: String {
        case queued = "等待"
        case running = "运行中"
        case done = "完成"
        case failed = "失败"
    }

    struct Item: Identifiable {
        var id = UUID()
        var prompt: String
        var state: State = .queued
        var output = ""
        var error: String?
        var startedAt: Date?
        var finishedAt: Date?

        var elapsed: TimeInterval {
            guard let s = startedAt else { return 0 }
            return (finishedAt ?? Date()).timeIntervalSince(s)
        }
    }

    @Published var items: [Item] = []
    @Published var running = false
    @Published var concurrency = 2

    private var active = 0
    private var provider: Provider?
    private var key = ""
    private var system = ""

    // MARK: 装载任务

    /// 每行一条；空行忽略
    func load(text: String) {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        items = lines.map { Item(prompt: $0) }
    }

    func reset() {
        guard !running else { return }
        items = []
    }

    // MARK: 启动

    func start(provider p: Provider, key k: String, system sys: String) {
        guard !running, !items.isEmpty else { return }
        guard !k.isEmpty else {
            items[0].error = "没有 API Key"
            items[0].state = .failed
            return
        }
        provider = p
        key = k
        system = sys
        running = true
        active = 0

        for i in items.indices where items[i].state == .done || items[i].state == .failed {
            items[i].state = .queued
            items[i].output = ""
            items[i].error = nil
        }
        pump()
    }

    func cancel() {
        for i in items.indices where items[i].state == .running {
            items[i].state = .failed
            items[i].error = "已取消"
            items[i].finishedAt = Date()
        }
        active = 0
        running = false
    }

    // MARK: 调度

    private func pump() {
        guard running, let p = provider else { return }

        // 同步标记，避免 while 反复选中同一条（子 agent 踩过的坑）
        while active < max(1, concurrency) {
            guard let idx = items.firstIndex(where: { $0.state == .queued }) else { break }
            items[idx].state = .running
            items[idx].startedAt = Date()
            active += 1

            let id = items[idx].id
            let prompt = items[idx].prompt
            Task { await execute(id: id, prompt: prompt, provider: p) }
        }

        if active == 0 && !items.contains(where: { $0.state == .queued }) {
            running = false
        }
    }

    private func execute(id: UUID, prompt: String, provider p: Provider) async {
        var text = ""
        var failure: String?

        do {
            let reply = try await LLMService.shared.chat(
                provider: p, key: key,
                system: system,
                messages: [.user(prompt)],
                tools: [])
            text = reply.text
            if text.isEmpty { failure = "空回复" }
        } catch {
            failure = error.localizedDescription
        }

        finish(id, text: text, error: failure)
        active -= 1
        pump()
    }

    private func finish(_ id: UUID, text: String, error: String?) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].output = text
        items[i].error = error
        items[i].state = error == nil ? .done : .failed
        items[i].finishedAt = Date()
    }

    // MARK: 汇总

    var summaryText: String {
        items.enumerated().map { i, it in
            """
            #\(i + 1) \(it.prompt)
            \(it.error == nil ? it.output : "错误：\(it.error!)")
            """
        }.joined(separator: "\n\n")
    }
}
