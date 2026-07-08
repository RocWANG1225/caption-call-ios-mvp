import AVFoundation
import Speech
import UIKit

@MainActor
final class CallSession: ObservableObject {
    enum State: Equatable {
        case idle
        case ready
        case starting
        case listening
        case muted
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lines: [TranscriptLine] = []
    @Published private(set) var partialText = ""
    @Published private(set) var inputLevel: Float = 0
    @Published private(set) var permissionStatus = "准备为电话或微信外放生成字幕"
    @Published private(set) var routeStatus = "麦克风待命"
    @Published private(set) var isMicrophoneEnabled = false

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh_CN"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var isInputTapInstalled = false
    private var isStoppingIntentionally = false

    var latestText: String {
        if case .failed(let message) = state {
            return message
        }
        if !partialText.isEmpty {
            return partialText
        }
        return lines.last?.text ?? "打开电话或微信扬声器后，点开始字幕"
    }

    var recentLines: [TranscriptLine] {
        Array(lines.suffix(5).reversed())
    }

    func prepare() {
        refreshPermissions()
        if state == .idle {
            state = .ready
        }
    }

    func refreshPermissions() {
        let microphoneReady = AVAudioApplication.shared.recordPermission == .granted
        let speechReady = SFSpeechRecognizer.authorizationStatus() == .authorized

        switch (microphoneReady, speechReady) {
        case (true, true):
            permissionStatus = "权限已开启，可以开始实时字幕"
        case (false, true):
            permissionStatus = "需要开启麦克风权限"
        case (true, false):
            permissionStatus = "需要开启语音识别权限"
        case (false, false):
            permissionStatus = "需要开启麦克风和语音识别权限"
        }
    }

    func startCaptioning() {
        guard state != .starting, state != .listening else { return }
        Task {
            await beginCaptioning()
        }
    }

    func toggleMicrophone() {
        switch state {
        case .listening:
            muteMicrophone()
        case .muted:
            startCaptioning()
        case .ready, .idle, .failed:
            startCaptioning()
        case .starting:
            break
        }
    }

    func stopCaptioning() {
        stopAudio(keepText: true)
        isMicrophoneEnabled = false
        inputLevel = 0
        routeStatus = "字幕已结束"
        state = .ready
    }

    func clearTranscript() {
        lines.removeAll()
        partialText = ""
    }

    private func beginCaptioning() async {
        state = .starting

        do {
            try await requestPermissions()
            try startMicrophoneCaptioning()
            isMicrophoneEnabled = true
            UIApplication.shared.isIdleTimerDisabled = true
            state = .listening
            appendSystem("实时字幕已开始。请把电话、微信或 FaceTime 切到扬声器外放。")
        } catch {
            stopAudio(keepText: true)
            isMicrophoneEnabled = false
            UIApplication.shared.isIdleTimerDisabled = false
            state = .failed("启动失败：\(error.localizedDescription)")
        }
    }

    private func muteMicrophone() {
        stopAudio(keepText: true)
        isMicrophoneEnabled = false
        inputLevel = 0
        routeStatus = "麦克风已关闭"
        state = .muted
    }

    private func requestPermissions() async throws {
        let microphoneAllowed = await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { allowed in
                continuation.resume(returning: allowed)
            }
        }
        refreshPermissions()
        guard microphoneAllowed else {
            throw CallError.permissionDenied("需要允许麦克风权限。")
        }

        let speechAllowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        refreshPermissions()
        guard speechAllowed else {
            throw CallError.permissionDenied("需要允许语音识别权限。")
        }
    }

    private func startMicrophoneCaptioning() throws {
        stopAudioIfNeeded(keepText: true)
        isStoppingIntentionally = false

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            throw CallError.recognizerUnavailable
        }

        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try audioSession.setPreferredIOBufferDuration(0.02)
        try audioSession.setActive(true)
        updateRouteStatus()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        removeInputTapIfNeeded()
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
            Task { @MainActor in
                self?.updateInputLevel(from: buffer)
            }
        }
        isInputTapInstalled = true

        audioEngine.prepare()
        try audioEngine.start()

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.handleRecognition(result)
                }
                if let error, !self.isStoppingIntentionally {
                    self.stopAudio(keepText: true)
                    self.isMicrophoneEnabled = false
                    self.state = .failed("识别失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func handleRecognition(_ result: SFSpeechRecognitionResult) {
        let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        if result.isFinal {
            append(.local, text)
            partialText = ""
        } else {
            partialText = text
        }
    }

    private func updateInputLevel(from buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return }

        var sum: Float = 0
        for index in 0..<frameLength {
            sum += abs(channel[index])
        }
        inputLevel = min(1, sum / Float(frameLength) * 24)
        updateRouteStatus()
    }

    private func appendSystem(_ text: String) {
        append(.system, text)
    }

    private func append(_ speaker: TranscriptLine.Speaker, _ text: String) {
        if lines.last?.text == text { return }
        lines.append(TranscriptLine(speaker: speaker, text: text, date: Date()))
        if lines.count > 120 {
            lines.removeFirst(lines.count - 120)
        }
    }

    private func updateRouteStatus() {
        let route = AVAudioSession.sharedInstance().currentRoute
        let inputName = route.inputs.first?.portName ?? "无输入"
        routeStatus = "输入：\(inputName)"
    }

    private func stopAudio(keepText: Bool) {
        isStoppingIntentionally = true
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        removeInputTapIfNeeded()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        UIApplication.shared.isIdleTimerDisabled = false

        if keepText && !partialText.isEmpty {
            append(.local, partialText)
        }
        partialText = ""
    }

    private func stopAudioIfNeeded(keepText: Bool) {
        guard recognitionTask != nil || recognitionRequest != nil || audioEngine.isRunning || isInputTapInstalled else {
            return
        }
        stopAudio(keepText: keepText)
    }

    private func removeInputTapIfNeeded() {
        guard isInputTapInstalled else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        isInputTapInstalled = false
    }
}

enum CallError: LocalizedError {
    case permissionDenied(String)
    case recognizerUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionDenied(let message): message
        case .recognizerUnavailable: "当前设备暂时无法使用普通话语音识别。"
        }
    }
}
