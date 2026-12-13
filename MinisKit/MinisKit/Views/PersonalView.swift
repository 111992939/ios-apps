import SwiftUI

@MainActor
struct PersonalView: View {
    @ObservedObject private var store = PersonalStore.shared
    @EnvironmentObject private var st: AppState

    @State private var newPhrase = ""
    @State private var newHabit = ""
    @State private var showJournal = false
    @State private var journalText = ""

    var body: some View {
        List {
            // 收藏
            Section {
                if store.bookmarks.isEmpty {
                    Text("长按任意回复 → 收藏，就会出现在这里")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(store.bookmarks) { b in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(b.text)
                            .font(.system(size: 13))
                            .lineLimit(3)
                        HStack(spacing: 4) {
                            Text(b.conversation)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = b.text
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { idx in
                    for i in idx { store.removeBookmark(store.bookmarks[i].id) }
                }
            } header: {
                HStack {
                    Text("收藏")
                    Spacer()
                    Text("\(store.bookmarks.count)").foregroundStyle(.tertiary)
                }
            }

            // 常用语
            Section {
                ForEach(store.phrases) { p in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.title).font(.system(size: 13, weight: .medium))
                            Text(p.text)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if p.useCount > 0 {
                            Text("\(p.useCount) 次")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .onDelete { idx in
                    for i in idx { store.removePhrase(store.phrases[i].id) }
                }

                HStack {
                    TextField("添加常用语", text: $newPhrase)
                        .font(.system(size: 13))
                    Button("加入") {
                        store.addPhrase(newPhrase, newPhrase)
                        newPhrase = ""
                    }
                    .disabled(newPhrase.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("常用语")
            } footer: {
                Text("在输入框上方会显示成快捷按钮，点一下直接发送。")
            }

            // 日记
            Section {
                Button {
                    journalText = store.todayEntry?.text ?? ""
                    showJournal = true
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.todayEntry == nil ? "写今天" : "今天的日记")
                            if let e = store.todayEntry, !e.text.isEmpty {
                                Text(e.text)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer()
                        Image(systemName: "square.and.pencil")
                            .foregroundStyle(.tint)
                    }
                }

                ForEach(store.journal.prefix(10)) { e in
                    if e.day != PersonalStore.shared.todayKey {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.day).font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text(e.text)
                                .font(.system(size: 12))
                                .lineLimit(2)
                        }
                    }
                }
            } header: {
                Text("日记")
            }

            // 习惯
            Section {
                ForEach(store.habits) { h in
                    Button {
                        store.toggleHabit(h.id)
                    } label: {
                        HStack {
                            Image(systemName: h.todayDone
                                  ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18))
                                .foregroundStyle(h.todayDone ? .green : .secondary)
                            Text(h.name)
                                .font(.system(size: 14))
                                .foregroundStyle(.primary)
                            Spacer()
                            if h.streak > 0 {
                                Text("连续 \(h.streak) 天")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { idx in
                    for i in idx { store.removeHabit(store.habits[i].id) }
                }

                HStack {
                    TextField("新习惯，比如 早起", text: $newHabit)
                        .font(.system(size: 13))
                    Button("加入") {
                        store.addHabit(newHabit)
                        newHabit = ""
                    }
                    .disabled(newHabit.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("习惯打卡")
            } footer: {
                Text("点圆圈打卡，连续天数会自动算。")
            }
        }
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showJournal) {
            NavigationStack {
                VStack {
                    TextEditor(text: $journalText)
                        .font(.system(size: 14))
                        .padding(8)
                }
                .navigationTitle(PersonalStore.shared.todayKey)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("保存") {
                            store.saveToday(journalText)
                            showJournal = false
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }
}
