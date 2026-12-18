import UIKit

@MainActor
final class HapticEngine {
    static let shared = HapticEngine()

    private let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private let notificationGenerator = UINotificationFeedbackGenerator()
    private let selectionGenerator = UISelectionFeedbackGenerator()

    private init() {
        prepareAll()
    }

    func prepareAll() {
        lightGenerator.prepare()
        mediumGenerator.prepare()
        rigidGenerator.prepare()
        notificationGenerator.prepare()
        selectionGenerator.prepare()
    }

    func thresholdTick() {
        selectionGenerator.selectionChanged()
    }

    func keepConfirmed() {
        lightGenerator.impactOccurred(intensity: 0.85)
    }

    func trashStaged() {
        mediumGenerator.impactOccurred(intensity: 0.95)
    }

    func iceboxFrozen() {
        rigidGenerator.impactOccurred(intensity: 0.75)
    }

    func arenaChampionCrowned() {
        rigidGenerator.impactOccurred(intensity: 1.0)
    }

    func sprintMilestoneReached() {
        notificationGenerator.notificationOccurred(.success)
    }

    func undoTriggered() {
        lightGenerator.impactOccurred(intensity: 0.6)
    }
}
