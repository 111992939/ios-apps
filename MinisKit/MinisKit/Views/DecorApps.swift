import SwiftUI

/// 桌面「装饰应用」的轻量真功能：时钟 / 计算器 / 日历 / 记事 / 文件
struct DecorAppHost: View {
    let name: String

    var body: some View {
        switch name {
        case "时钟": ClockApp()
        case "计算器": CalculatorApp()
        case "日历": CalendarApp()
        case "备忘录", "记事": NotesApp()
        case "访达", "文件": FilesApp()
        case "终端", "Terminal": NavigationStack { ConsoleView() }
        default: DecorPlaceholder(name: name)
        }
    }
}

// MARK: - 时钟

struct ClockApp: View {
    @State private var now = Date()

    var body: some View {
        VStack(spacing: 8) {
            Text(now, style: .time)
                .font(.system(size: 54, weight: .thin, design: .rounded))
                .monospacedDigit()
            Text(now, style: .date)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            now = Date()
        }
    }
}

// MARK: - 计算器

struct CalculatorApp: View {
    @State private var expr = ""
    @State private var result = ""

    var body: some View {
        VStack(spacing: 12) {
            Text(expr.isEmpty ? "0" : expr)
                .font(.system(size: 28, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 16)
                .lineLimit(2)
            if !result.isEmpty {
                Text("= " + result)
                    .font(.system(size: 20, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 16)
            }

            let keys: [[String]] = [
                ["7", "8", "9", "÷"],
                ["4", "5", "6", "×"],
                ["1", "2", "3", "-"],
                ["C", "0", "=", "+"]
            ]
            VStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { c in
                            let k = keys[r][c]
                            Button {
                                tap(k)
                            } label: {
                                Text(k)
                                    .font(.system(size: 20, weight: .medium))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(Color(.secondarySystemBackground),
                                                in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.vertical, 10)
    }

    private func tap(_ k: String) {
        switch k {
        case "C":
            expr = ""; result = ""
        case "=":
            result = calc(expr)
        default:
            expr += k
        }
    }

    private func calc(_ s: String) -> String {
        guard !s.isEmpty else { return "" }
        let norm = s.replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "-", with: "+-")
        var total = 0.0
        for part in norm.split(separator: "+") {
            let p = String(part)
            var prod = 1.0
            let factors = p.split(separator: "*")
            if factors.isEmpty { continue }
            for f in factors {
                var divs = f.split(separator: "/")
                if divs.isEmpty { continue }
                prod *= Double(divs.removeFirst()) ?? 0
                for d in divs {
                    let v = Double(d) ?? 1
                    if v == 0 { return "错误" }
                    prod /= v
                }
            }
            total += prod
        }
        if total == total.rounded() { return String(Int(total)) }
        return String(format: "%.4f", total)
    }
}

// MARK: - 日历

struct CalendarApp: View {
    @State private var month = Date()

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                Spacer()
                Text(month, format: .dateTime.year().month())
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)

            let cells = monthCells()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 4) {
                ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { w in
                    Text(w).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                ForEach(0..<cells.count, id: \.self) { i in
                    if let d = cells[i] {
                        let isToday = Calendar.current.isDateInToday(d)
                        Text("\(Calendar.current.component(.day, from: d))")
                            .font(.system(size: 13, weight: isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? .white : .primary)
                            .frame(width: 28, height: 28)
                            .background(isToday ? Color.accentColor : Color.clear, in: Circle())
                    } else {
                        Color.clear.frame(width: 28, height: 28)
                    }
                }
            }
            .padding(.horizontal, 10)

            Spacer()
        }
        .padding(.top, 14)
    }

    private func shift(_ n: Int) {
        month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month
    }

    private func monthCells() -> [Date?] {
        let cal = Calendar.current
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let range = cal.range(of: .day, in: .month, for: start) else { return [] }
        let firstWeek = cal.component(.weekday, from: start) - 1
        var out: [Date?] = Array(repeating: nil, count: firstWeek)
        for d in range { out.append(cal.date(byAdding: .day, value: d - 1, to: start)) }
        return out
    }
}

// MARK: - 记事

struct NotesApp: View {
    @AppStorage("decor.notes") private var notes = ""
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            TextEditor(text: $text)
                .font(.system(size: 13))
                .padding(8)
            HStack {
                Text("\(text.count) 字")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("保存") { notes = text }
                    .font(.footnote.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .onAppear { text = notes }
    }
}

// MARK: - 文件（work 目录）

struct FilesApp: View {
    @State private var files: [(String, Int)] = []

    var body: some View {
        List {
            if files.isEmpty {
                Text("work/ 目录是空的").foregroundStyle(.secondary)
            }
            ForEach(files, id: \.0) { f in
                HStack {
                    Image(systemName: "doc.text")
                    Text(f.0).lineLimit(1)
                    Spacer()
                    Text(byteText(f.1)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        let work = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("work")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: work.path)) ?? []
        files = names.sorted().map { n in
            let sz = (try? FileManager.default.attributesOfItem(
                atPath: work.appendingPathComponent(n).path)[.size] as? Int) ?? 0
            return (n, sz)
        }
    }

    private func byteText(_ b: Int) -> String {
        if b > 1024 * 1024 { return String(format: "%.1f MB", Double(b) / 1048576) }
        if b > 1024 { return String(format: "%.1f KB", Double(b) / 1024) }
        return "\(b) B"
    }
}

// MARK: - 占位

struct DecorPlaceholder: View {
    let name: String

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "app.fill").font(.system(size: 34)).foregroundStyle(.secondary)
            Text(name).font(.system(size: 16, weight: .semibold))
            Text("这是桌面装饰").font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
