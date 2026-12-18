import UIKit

@MainActor
final class HapticEngine {
    static let shared = HapticEngine()

    var isEnabled: Bool = true

    private let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private let notificationGenerator = UINotificationFeedbackGenerator()
    private let selectionGenerator = UISelectionFeedbackGenerator()

    private init() {
        prepareAll()
    }

    func prepareAll() {
        guard isEnabled else { return }
        lightGenerator.prepare()
        mediumGenerator.prepare()
        rigidGenerator.prepare()
        notificationGenerator.prepare()
        selectionGenerator.prepare()
    }

    func thresholdTick() {
        guard isEnabled else { return }
        selectionGenerator.selectionChanged()
    }

    func keepConfirmed() {
        guard isEnabled else { return }
        lightGenerator.impactOccurred(intensity: 0.85)
    }

    func trashStaged() {
        guard isEnabled else { return }
        mediumGenerator.impactOccurred(intensity: 0.95)
    }

    func iceboxFrozen() {
        guard isEnabled else { return }
        rigidGenerator.impactOccurred(intensity: 0.75)
    }

    func arenaChampionCrowned() {
        guard isEnabled else { return }
        rigidGenerator.impactOccurred(intensity: 1.0)
    }

    func sprintMilestoneReached() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.success)
    }

    func undoTriggered() {
        guard isEnabled else { return }
        lightGenerator.impactOccurred(intensity: 0.6)
    }
}
