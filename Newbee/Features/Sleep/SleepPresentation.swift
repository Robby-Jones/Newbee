import NewbeeKit
import NewbeeShared
import SwiftUI
import UIKit

extension View {
    /// Hosts the sleep sheet, haptics and errors for the whole app.
    func sleepPresentation(_ model: SleepUIModel?) -> some View {
        modifier(SleepPresentation(model: model))
    }

    /// Shows the sleep undo toast at the bottom of this view's safe area, inside each tab so it
    /// sits above the tab bar.
    func sleepToastHost(_ model: SleepUIModel?) -> some View {
        modifier(SleepToastHost(model: model))
    }
}

private struct SleepToastHost: ViewModifier {
    let model: SleepUIModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let model {
            content
                .overlay(alignment: .bottom) {
                    if let toast = model.toast {
                        SleepToastView(toast: toast, onUndo: { model.undo() }, onExpire: { model.dismissToast(id: toast.id) })
                            .padding(.bottom, NBSpacing.s)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .nbState, value: model.toast)
        } else {
            content
        }
    }
}

private struct SleepPresentation: ViewModifier {
    let model: SleepUIModel?

    func body(content: Content) -> some View {
        if let model {
            content
                .sheet(item: Binding(get: { model.editor }, set: { model.editor = $0 })) { request in
                    SleepEditSheet(model: model, draft: request.draft)
                }
                .sensoryFeedback(trigger: model.feedback) { _, event in event?.sensoryFeedback }
                .alert(
                    "Something went wrong",
                    isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(model.errorMessage ?? "")
                }
        } else {
            content
        }
    }
}

/// "Nap saved · 45 min  [Undo]", same look as the other undo toasts.
private struct SleepToastView: View {
    let toast: SleepUIModel.Toast
    let onUndo: () -> Void
    let onExpire: () -> Void

    var body: some View {
        HStack(spacing: NBSpacing.m) {
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            Spacer(minLength: NBSpacing.s)
            Button("Undo", action: onUndo)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(NBColor.accent)
                .frame(minWidth: NBLayout.minHitTarget, minHeight: NBLayout.minHitTarget)
                .accessibilityIdentifier("sleep.undo")
        }
        .padding(.leading, NBSpacing.l)
        .padding(.trailing, NBSpacing.s)
        .background(.regularMaterial, in: .capsule)
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .padding(.horizontal, NBSpacing.l)
        .task(id: toast.id) {
            let lifetime = UIAccessibility.isVoiceOverRunning ? UndoToast.lifetime * 2 : UndoToast.lifetime
            try? await Task.sleep(for: lifetime)
            if !Task.isCancelled { onExpire() }
        }
    }
}

// MARK: - Display

/// Display text for sleep.
enum SleepText {
    static let symbol = "moon.zzz.fill"

    static func kind(_ entry: SleepEntry) -> String {
        entry.period() == .nap ? String(localized: "Nap") : String(localized: "Night sleep")
    }

    /// "Nap · 45 min". Only for finished sleep.
    static func title(_ entry: SleepEntry) -> String {
        "\(kind(entry)) · \(DurationText.short(entry.duration(at: .now)))"
    }

    /// "Nap saved · 45 min", or "Sleep timer started" for one saved as still asleep.
    static func saved(_ entry: SleepEntry) -> String {
        guard !entry.isRunning else { return String(localized: "Sleep timer started") }
        let length = DurationText.short(entry.duration(at: .now))
        return entry.period() == .nap
            ? String(localized: "Nap saved · \(length)")
            : String(localized: "Night sleep saved · \(length)")
    }

    static func message(for problem: SleepValidationError) -> String {
        switch problem {
        case .startInFuture:
            String(localized: "The start can't be in the future.")
        case .endInFuture:
            String(localized: "The wake-up time can't be in the future.")
        case .endNotAfterStart:
            String(localized: "Your baby has to wake up after falling asleep.")
        case .tooLong(let maximumSeconds):
            String(localized: "A sleep can't be more than \(Int(maximumSeconds / 3600)) hours.")
        case .alreadyAsleep:
            String(localized: "The sleep timer is already running. Add a wake-up time, or end that sleep first.")
        }
    }
}

/// One finished sleep in History and Home's Recent list: time, blue rail, nap or night with its
/// length, when the baby woke, note.
struct SleepRow: View {
    let entry: SleepEntry

    var body: some View {
        HStack(alignment: .top, spacing: NBSpacing.m) {
            Text(entry.startedAt, format: .dateTime.hour().minute())
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(NBColor.secondaryText)
                .frame(minWidth: 64, alignment: .leading)

            Capsule()
                .fill(NBColor.sleep)
                .frame(width: 4)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: NBSpacing.xs) {
                HStack(spacing: NBSpacing.s) {
                    Image(systemName: SleepText.symbol)
                        .font(.subheadline)
                        .foregroundStyle(NBColor.sleepInk)
                        .accessibilityHidden(true)
                    Text(SleepText.title(entry))
                        .font(.body.weight(.semibold))
                }
                if let end = entry.endedAt {
                    Text("Woke up at \(end, format: .dateTime.hour().minute())")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(NBColor.secondaryText)
                }
                if !entry.notes.isEmpty {
                    Label {
                        Text(entry.notes)
                            .lineLimit(6)
                    } icon: {
                        Image(systemName: "note.text")
                            .accessibilityHidden(true)
                    }
                    .font(.footnote)
                    .foregroundStyle(NBColor.secondaryText)
                    .padding(.horizontal, NBSpacing.s)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NBColor.sleep.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, NBSpacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

extension SleepUIModel {
    /// A model on an in-memory store with a finished nap, and one in progress if `asleep`.
    static func preview(asleep: Bool = false) -> SleepUIModel {
        var entries = [
            SleepEntry(startedAt: .now.addingTimeInterval(-7500), endedAt: .now.addingTimeInterval(-4800)),
        ]
        if asleep { entries.append(SleepEntry(startedAt: .now.addingTimeInterval(-2538))) }
        return SleepUIModel(log: SleepLog(repository: InMemorySleepRepository(entries: entries), clock: SystemClock()))
    }
}
