import Foundation

/// Says guidance out loud. On a device: `SpeechSynthesizerGuide` (speech OUTPUT only). In the simulator and in
/// tests: `SilentSpeechGuide`.
public protocol SpeechGuiding: Sendable {
    /// Says the phrase. A phrase with `interruptsSpeech` replaces whatever is being said; others queue up.
    func speak(_ phrase: GuidancePhrase) async
    /// Stops talking and drops anything queued.
    func stop() async
}

/// Says nothing and remembers what it would have said.
public actor SilentSpeechGuide: SpeechGuiding {
    /// Every phrase handed to `speak`, in order.
    public private(set) var spoken: [GuidancePhrase] = []
    public private(set) var stopCount = 0

    public init() {}

    public func speak(_ phrase: GuidancePhrase) async {
        spoken.append(phrase)
    }

    public func stop() async {
        stopCount += 1
    }

    /// The texts only.
    public var spokenTexts: [String] { spoken.map(\.text) }
}
