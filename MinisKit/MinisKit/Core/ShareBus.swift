import SwiftUI
import UIKit

/// 让 AI 能把文件交给系统分享面板（例如发给「万能签」完成签名安装）
@MainActor
final class ShareBus: ObservableObject {
    static let shared = ShareBus()

    struct Item: Identifiable {
        let id = UUID()
        let url: URL
    }

    @Published var item: Item?

    func share(_ url: URL) {
        item = Item(url: url)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - 工具声明

extension ToolRunner {
    static let installSpecs: [ToolSpec] = [
        ToolSpec(
            name: "install_app",
            description: """
            请求安装一个 IPA。会先弹出确认卡，用户同意后才继续。\
            注意：iOS 26 不允许 App 内直接安装，实际流程是弹出分享面板，\
            用户选择「万能签」之类的签名工具完成安装。所以调用后要告诉用户下一步点哪里。
            """,
            parameters: [
                "path": ["type": "string", "description": "IPA 在工作区或沙盒中的路径"],
                "name": ["type": "string", "description": "App 名称，用于提示"]
            ],
            required: ["path"]),

        ToolSpec(
            name: "share_file",
            description: "把工作区里的文件交给系统分享面板（发给其他 App、存到文件、分享等）。",
            parameters: ["path": ["type": "string"]],
            required: ["path"])
    ]
}
