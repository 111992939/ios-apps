import SwiftUI

/// 创造模式页：对话界面由 Documents/creative 里的 HTML/CSS/JS 决定
@MainActor
struct CreativePage: View {
    @ObservedObject private var session = CreativeSession.shared

    var body: some View {
        VStack(spacing: 0) {
            CreativeChatView()
        }
        .navigationTitle("创造模式")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    session.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .onAppear {
            session.installTemplateIfNeeded()
        }
    }
}
