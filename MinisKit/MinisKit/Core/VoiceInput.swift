import Foundation
import Speech
import AVFoundation
import Combine

/// 语音输入：麦克风 → 实时转文字（中文优先，尽量用设备端识别）
@MainActor
final class VoiceInput: ObservableObject {
    static let shared = VoiceInput()

    @Published var recording = false
    @Published var error: String?

    /// 每次识别到的新文本（增量回调）
    var onText: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var lastText = ""

    func toggle(onText: @escaping (String) -> Void) {
        self.onText = onText
        if recording { stop() } else { start() }
    }

    func start() {
        Task {
            guard await askPermission() else { return }
            do {
                try begin()
            } catch {
                self.error = error.localizedDescription
                stop()
            }
        }
    }

    private func askPermission() async -> Bool {
        let mic: Bool = await withCheckedContinuation { c in
            AVAudioApplication.requestRecordPermission { ok in
                c.resume(returning: ok)
            }
        }
        guard mic else {
            error = "没有麦克风权限，去 设置 → Lumo 打开"
            return false
        }
        let sp: Bool = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { st in
                c.resume(returning: st == .authorized)
            }
        }
        guard sp else {
            error = "没有语音识别权限，去 设置 → Lumo 打开"
            return false
        }
        return true
    }

    private func begin() throws {
        guard let rec = recognizer, rec.isAvailable else {
            error = "中文语音识别暂不可用"
            return
        }
        stop()
        lastText = ""

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if rec.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }

        let e = AVAudioEngine()
        let input = e.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0 else {
            error = "麦克风不可用"
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in
            req.append(buf)
        }
        e.prepare()
        try e.start()

        task = rec.recognitionTask(with: req) { [weak self] result, err in
            guard let self else { return }
            if let r = result {
                let s = r.bestTranscription.formattedString
                Task { @MainActor in
                    guard s != self.lastText else { return }
                    self.lastText = s
                    self.onText?(s)
                }
                if r.isFinal {
                    Task { @MainActor in self.stop() }
                }
            }
            if let err {
                Task { @MainActor in
                    self.error = err.localizedDescription
                    self.stop()
                }
            }
        }

        engine = e
        request = req
        recording = true
        error = nil
    }

    func stop() {
        if let e = engine {
            e.inputNode.removeTap(onBus: 0)
            e.stop()
        }
        request?.endAudio()
        task?.cancel()
        engine = nil
        request = nil
        task = nil
        if recording { recording = false }
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }
}
