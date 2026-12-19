import SwiftUI

/// 编程助手：opencode 的同类物——用「代码专家」角色跑对话，带完整工具链
@MainActor
struct CodeAgentView: View {
    @EnvironmentObject private var st: AppState
    @State private var ready = false

    var body: some View {
        ChatView()
            .onAppear {
                if !ready {
                    ready = true
                    // 进这个页面自动切到「代码专家」角色
                    if let p = PersonaStore.shared.list.first(where: { $0.name == "代码专家" }) {
                        PersonaStore.shared.select(p.id)
                    }
                }
            }
    }
}
