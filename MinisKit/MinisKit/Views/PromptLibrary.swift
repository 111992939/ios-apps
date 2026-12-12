import SwiftUI

struct PromptTemplate: Identifiable, Hashable {
    var id: String { title }
    let icon: String
    let title: String
    let hint: String
    let text: String
}

enum PromptLibrary {
    static let all: [PromptTemplate] = [
        PromptTemplate(icon: "globe", title: "做个网页",
                       hint: "生成单文件 HTML 到 work/",
                       text: "帮我做一个网页：所有样式和脚本内联在一个 HTML 文件里，写到 work/ 下，做完用 open_url 打开预览。需求："),
        PromptTemplate(icon: "text.alignleft", title: "总结要点",
                       hint: "长文压成几条",
                       text: "把下面的内容总结成要点，保留数字和结论，控制在 5 条以内：\n\n"),
        PromptTemplate(icon: "character.book.closed", title: "翻译",
                       hint: "中英互译，保持语气",
                       text: "翻译成英文，保持原意和语气，专业术语保留原文：\n\n"),
        PromptTemplate(icon: "chevron.left.forwardslash.chevron.right", title: "改代码",
                       hint: "定位问题并给修改",
                       text: "看下这段代码哪里有问题，直接用 fs_edit 改好，然后说明改了什么：\n\n"),
        PromptTemplate(icon: "magnifyingglass", title: "查资料",
                       hint: "搜完给结论",
                       text: "帮我查一下，先用 web_search 找资料，再用 web_read 读正文，最后给我结论和出处："),
        PromptTemplate(icon: "wand.and.stars", title: "润色",
                       hint: "更自然、更短",
                       text: "把下面这段改得更自然、更简洁，不要改变意思：\n\n"),
        PromptTemplate(icon: "list.bullet.clipboard", title: "拆步骤",
                       hint: "把模糊需求变成可执行步骤",
                       text: "把这件事拆成可执行的步骤，按顺序列出来，每步说明用什么工具："),
        PromptTemplate(icon: "lightbulb", title: "给方案",
                       hint: "列 3 个思路再推荐",
                       text: "给这件事 3 个不同思路，比较优缺点，然后推荐一个并说明理由：")
    ]
}

@MainActor
struct PromptLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: String

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PromptLibrary.all) { t in
                        Button {
                            if draft.trimmingCharacters(in: .whitespaces).isEmpty {
                                draft = t.text
                            } else {
                                draft += "\n\n" + t.text
                            }
                            dismiss()
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: t.icon)
                                    .font(.system(size: 15))
                                    .foregroundStyle(.tint)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text(t.hint)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.down.left.circle")
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } footer: {
                    Text("点一条就会填进输入框，可以再改。")
                }
            }
            .navigationTitle("提示词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
