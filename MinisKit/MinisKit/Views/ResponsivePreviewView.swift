import SwiftUI

@MainActor
struct ResponsivePreviewView: View {
    @State private var urlText = ""
    @State private var deviceIndex = 1
    @State private var dark = false
    @State private var loading = true
    @State private var current: URL?

    private let devices: [(name: String, w: CGFloat, h: CGFloat)] = [
        ("iPhone SE", 375, 667),
        ("iPhone 15", 393, 852),
        ("15 Pro Max", 430, 932),
        ("iPad mini", 744, 1133)
    ]

    private var device: (name: String, w: CGFloat, h: CGFloat) {
        devices[min(deviceIndex, devices.count - 1)]
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    TextField("https://example.com", text: $urlText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .onSubmit { load() }
                    Button {
                        load()
                    } label: {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .font(.system(size: 24))
                    }
                }

                HStack(spacing: 8) {
                    Picker("", selection: $deviceIndex) {
                        ForEach(0..<devices.count, id: \.self) { i in
                            Text(devices[i].name).tag(i)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button {
                        dark.toggle()
                    } label: {
                        Image(systemName: dark ? "moon.fill" : "sun.max")
                            .font(.system(size: 13))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(.secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                HStack(spacing: 6) {
                    Text("\(Int(device.w)) × \(Int(device.h))")
                    Text("·")
                    Text(dark ? "深色" : "浅色")
                }
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            GeometryReader { geo in
                let s = min(1, min((geo.size.width - 24) / device.w,
                                   (geo.size.height - 24) / device.h))
                ZStack {
                    if let u = current {
                        WebView(source: .url(u), loading: $loading)
                            .frame(width: device.w, height: device.h)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                            }
                            .scaleEffect(s)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "rectangle.on.rectangle")
                                .font(.system(size: 36))
                                .foregroundStyle(.tint)
                            Text("输入网址开始预览")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("响应式预览")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(dark ? .dark : .light)
    }

    private func load() {
        var s = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        if !s.contains("://") { s = "https://" + s }
        if let u = URL(string: s) {
            current = u
            loading = true
        }
    }
}
