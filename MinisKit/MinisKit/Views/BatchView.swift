import SwiftUI

@MainActor
struct BatchView: View {
    @EnvironmentObject private var st: AppState
    @ObservedObject private var batch = BatchRunner.shared

    @State private var input = ""
    @State private var concurrency = 2
    @State private var showInput = true

    var body: some View {
        List {
            if showInput {
                Section {
                    TextEditor(text: $input)
                        .font(.system(size: 13))
                        .frame(minHeight: 120)
                        .overlay(alignment: .topLeading) {
                            if input.isEmpty {
                                Text("每行一条任务，例如：\n翻译成英文：今天天气不错\n把这句话改得更正式\n给这段起个标题")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }

                    HStack {
                        Text("并发")
                        Spacer()
                        Stepper("\(concurrency)", value: $concurrency, in: 1...4)
                            .fixedSize()
                    }

                    Button {
                        batch.concurrency = concurrency
                        batch.load(text: input)
                        if let p = st.current {
                            batch.start(provider: p, key: st.apiKey(for: p),
                                        system: "回答简洁，直接给结果，不要寒暄。")
                        }
                        showInput = false
                    } label: {
                        Label("开始批量", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("任务")
                } footer: {
                    Text("用的是当前模型。并发越高越容易触发限流，2 比较稳。")
                }
            }

            if !batch.items.isEmpty {
                Section {
                    HStack {
                        Text(batch.running ? "运行中" : "已结束")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(batch.items.filter { $0.state == .done }.count)/\(batch.items.count)")
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if batch.running {
                            Button("停止") { batch.cancel() }
                                .font(.footnote)
                        }
                    }

                    ForEach(batch.items) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .top, spacing: 6) {
                                stateIcon(item.state)
                                Text(item.prompt)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            if !item.output.isEmpty {
                                Text(item.output)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(6)
                            }
                            if let e = item.error {
                                Text(e)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                                    .lineLimit(3)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                } header: {
                    Text("结果")
                }

                Section {
                    Button {
                        UIPasteboard.general.string = batch.summaryText
                    } label: {
                        Label("复制全部结果", systemImage: "doc.on.doc")
                    }
                    Button {
                        showInput = true
                    } label: {
                        Label("重新输入任务", systemImage: "square.and.pencil")
                    }
                    Button(role: .destructive) {
                        batch.reset()
                        showInput = true
                    } label: {
                        Label("清空", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("批量处理")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func stateIcon(_ s: BatchRunner.State) -> some View {
        switch s {
        case .queued:
            Image(systemName: "circle.dotted")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        case .running:
            ProgressView().scaleEffect(0.55).frame(width: 14)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.red)
        }
    }
}
