import UIKit

@MainActor
final class HapticManager {
    static let shared = HapticManager()

    private let selection = UISelectionFeedbackGenerator()
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)

    private init() {}

    func prepare() {
        selection.prepare()
        lightImpact.prepare()
        mediumImpact.prepare()
    }

    func detent() {
        selection.selectionChanged()
        selection.prepare()
    }

    func heavySwitch() {
        mediumImpact.impactOccurred(intensity: 0.9)
        mediumImpact.prepare()
    }

    func softTap() {
        lightImpact.impactOccurred(intensity: 0.65)
        lightImpact.prepare()
    }
}
