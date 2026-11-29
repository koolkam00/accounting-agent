#if canImport(SwiftUI)
import SwiftUI

/// Animates changes of a value, unless the reader has turned on Reduce Motion, in which case the
/// change is applied at once. Components animate only through this modifier.
private struct MotionSafeAnimationModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let animation: Animation
    private let value: Value

    init(animation: Animation, value: Value) {
        self.animation = animation
        self.value = value
    }

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// Like `animation(_:value:)`, but respects `accessibilityReduceMotion`.
    public func motionSafeAnimation<Value: Equatable>(_ animation: Animation = .easeInOut(duration: 0.25),
                                                      value: Value) -> some View {
        modifier(MotionSafeAnimationModifier(animation: animation, value: value))
    }
}
#endif
