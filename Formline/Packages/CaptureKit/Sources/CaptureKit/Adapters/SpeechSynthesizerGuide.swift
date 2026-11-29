#if os(iOS)
import AVFoundation
import Foundation

/// Speaks the guidance with the system speech synthesizer. Speech OUTPUT only: nothing here listens.
///
/// The synthesizer is told to use the system's own speech session (`usesApplicationAudioSession = false`), which
/// mixes with and lowers ("ducks") whatever the runner is listening to instead of stopping it, and leaves the
/// app's own session untouched.
@MainActor
public final class SpeechSynthesizerGuide: SpeechGuiding {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice?

    /// - Parameter languageCode: BCP 47 code of the voice. The script is English, so the default is the system
    ///   voice when the system speaks English and US English otherwise.
    public init(languageCode: String? = nil) {
        let system = AVSpeechSynthesisVoice.currentLanguageCode()
        let code = languageCode ?? (system.hasPrefix("en") ? system : "en-US")
        voice = AVSpeechSynthesisVoice(language: code)
        synthesizer.usesApplicationAudioSession = false
    }

    public func speak(_ phrase: GuidancePhrase) async {
        if phrase.interruptsSpeech {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: phrase.text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    public func stop() async {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
#endif
