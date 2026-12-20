import AVFoundation
import Combine
import NaturalLanguage

@MainActor final class ReplyVoice: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
  private let synth = AVSpeechSynthesizer()
  @Published private(set) var speaking = false
  private var current: ObjectIdentifier?
  override init() {
    super.init()
    synth.delegate = self
  }
  func play(_ text: String) {
    stop()
    guard !text.isEmpty, text != "✓" else { return }
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
      try session.setActive(true)
    } catch { return }
    let lang = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue ?? "en"
    let locale = lang.hasPrefix("zh") ? "zh-CN" : lang == "en" ? "en-AU" : lang
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice =
      AVSpeechSynthesisVoice.speechVoices().filter { $0.language == locale }.max {
        $0.quality.rawValue < $1.quality.rawValue
      } ?? AVSpeechSynthesisVoice(language: locale)
    utterance.rate = 0.47
    current = ObjectIdentifier(utterance)
    speaking = true
    synth.speak(utterance)
  }
  func stop() {
    guard speaking else { return }
    current = nil
    synth.stopSpeaking(at: .immediate)
    releaseSession()
  }
  private func releaseSession() {
    speaking = false
    current = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    let id = ObjectIdentifier(utterance)
    Task { @MainActor in if self.current == id { self.releaseSession() } }
  }
}
