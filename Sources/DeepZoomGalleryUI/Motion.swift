import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Shared motion for the SwiftUI apps, matching `motion.css` in the desktop apps.
///
/// Every helper here turns its animation off when Reduce Motion is on, so call sites
/// never need their own check. Haptics use SwiftUI's `.sensoryFeedback`, which already
/// follows the system's own haptics setting.
///
/// Use:
/// - `withMotion { model.items.remove(at: i) }` in place of `withAnimation`.
/// - `.motion(value: isExpanded)` in place of `.animation(.easeOut, value:)`.
/// - `.listMotion(value: items.map(\.id))` on a list or grid whose rows come and go.
/// - `.rollingNumber(count)` on a `Text` that shows a counter or a percent.
/// - `.doneBounce(savedCount)` on a done icon, so it bounces each time the value changes.
/// - `.haptic(.success, trigger: doneCount)` for an iPhone haptic (nothing on the Mac).
enum Motion {
    static let fast: Double = 0.12
    static let normal: Double = 0.18
    static let slow: Double = 0.26

    /// Taps, toggles and small state changes.
    static var quick: Animation { .easeOut(duration: fast) }
    /// Things that appear, move or change size.
    static var standard: Animation { .easeOut(duration: normal) }
    /// Larger changes such as a panel opening.
    static var gentle: Animation { .easeInOut(duration: slow) }
    /// Rows that come, go or move in a list or grid.
    static var list: Animation { .spring(response: 0.3, dampingFraction: 0.9) }

    /// The system's Reduce Motion setting, for code outside a view.
    @MainActor static var reduceMotion: Bool {
        #if os(iOS)
        UIAccessibility.isReduceMotionEnabled
        #elseif os(macOS)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        false
        #endif
    }
}

/// `withAnimation` that does nothing extra when Reduce Motion is on.
@MainActor
@discardableResult
func withMotion<Result>(_ animation: Animation = Motion.standard, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.reduceMotion ? nil : animation, body)
}

extension View {
    /// Animates changes to `value` with the shared timing, or not at all when Reduce Motion is on.
    func motion<V: Equatable>(_ animation: Animation = Motion.standard, value: V) -> some View {
        modifier(MotionOnChange(animation: animation, value: value))
    }

    /// The standard animation for a list or grid whose rows come, go or move.
    /// Pass the rows' ids so only real changes animate.
    func listMotion<V: Equatable>(value: V) -> some View {
        modifier(MotionOnChange(animation: Motion.list, value: value))
    }

    /// Digits roll to the new value, for counters and percents.
    func rollingNumber<V: Equatable>(_ value: V) -> some View {
        modifier(RollingNumber(value: value))
    }

    /// An iPhone haptic each time `trigger` changes. Does nothing on the Mac.
    func haptic<V: Equatable>(_ feedback: SensoryFeedback, trigger: V) -> some View {
        #if os(iOS)
        sensoryFeedback(feedback, trigger: trigger)
        #else
        self
        #endif
    }

    /// A short bounce on an SF Symbol each time `trigger` changes, for a done or saved icon.
    func doneBounce<V: Equatable>(_ trigger: V) -> some View {
        modifier(DoneBounce(trigger: trigger))
    }
}

private struct MotionOnChange<V: Equatable>: ViewModifier {
    @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

private struct RollingNumber<V: Equatable>: ViewModifier {
    @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: V

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : Motion.standard, value: value)
    }
}

private struct DoneBounce<V: Equatable>: ViewModifier {
    @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: V

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.symbolEffect(.bounce, value: trigger)
        }
    }
}
