import AVFoundation
import Combine
import Speech
import SwiftUI

@MainActor final class Dictation: ObservableObject {
  @Published var active = false
  @Published var status = ""
  private let engine = AVAudioEngine()
  private var task: SFSpeechRecognitionTask?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var token = UUID()
  static func authorize() async -> Bool {
    let result = await withCheckedContinuation { c in
      SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
    }
    guard result == .authorized else { return false }
    return await AVAudioApplication.requestRecordPermission()
  }
  func start(onFinal: @escaping (String) -> Void = { _ in }, _ update: @escaping (String) -> Void)
    async
  {
    let id = UUID()
    token = id
    let auth = await withCheckedContinuation { continuation in
      SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
    }
    guard id == token else { return }
    guard auth == .authorized, await AVAudioApplication.requestRecordPermission(), id == token,
      let recognizer = SFSpeechRecognizer(
        locale: Locale(
          identifier: Locale.preferredLanguages.first?.hasPrefix("zh") == true ? "zh-CN" : "en-AU")),
      recognizer.supportsOnDeviceRecognition, recognizer.isAvailable
    else {
      status = "On-device dictation is unavailable. You can type your update."
      return
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement)
      try session.setActive(true)
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else {
        stop()
        status = "No microphone available. Type your update."
        return
      }
      let buffer = SFSpeechAudioBufferRecognitionRequest()
      buffer.requiresOnDeviceRecognition = true
      buffer.shouldReportPartialResults = true
      buffer.taskHint = .dictation
      request = buffer
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { data, _ in buffer.append(data)
      }
      active = true
      task = recognizer.recognitionTask(with: buffer) { [weak self] result, error in
        let transcript = result?.bestTranscription.formattedString
        let final = result?.isFinal == true && error == nil
        let done = final || error != nil
        Task { @MainActor in
          guard let self, self.token == id else { return }
          if let transcript { update(transcript) }
          if done {
            self.stop()
            self.status = "Review before sending."
            if final, let transcript { onFinal(transcript) }
          }
        }
      }
      try engine.start()
      status = "Listening on device…"
    } catch {
      stop()
      status = "Microphone unavailable. Type your update."
    }
  }
  func stop() {
    token = UUID()
    if active {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    active = false
    request?.endAudio()
    task?.cancel()
    task = nil
    request = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    status = ""
  }
}
#if DEBUG
  #Preview("Voice input") { NavigationStack { PreviewScreen(.voice) }.tint(evergreen) }
#endif
