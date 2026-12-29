import NewbeeKit
import NewbeeShared
import SwiftUI

/// The sleep timer on Home, under the three round buttons: starts it, then turns into the running
/// timer. It keeps its size and place, so nothing on Home moves.
///
/// ```
///  (moon)  Sleep                     [ Start ]
///          Awake 1 h 20 min
///
///  (moon)  Asleep 42:18            [ Woke up ]
///          Reminder at 11:07 PM
/// ```
struct SleepTimerRow: View {
    let model: SleepUIModel
    /// The current minute, for the time awake.
    let now: Date

    var body: some View {
        if let sleep = model.running {
            AsleepRow(model: model, sleep: sleep)
        } else {
            awake
        }
    }

    private var awake: some View {
        let caption = awakeCaption
        return Button {
            model.start()
        } label: {
            SleepRowLayout {
                SleepRowText(title: Text("Sleep"), caption: caption)
            } action: {
                SleepActionLabel(title: "Start")
            }
            .nbCardBackground()
            .overlay { SleepRowBorder() }
        }
        .buttonStyle(PressableButtonStyle())
        .foregroundStyle(Color.primary)
        .accessibilityLabel("Start sleep timer")
        .accessibilityValue(caption)
        .accessibilityIdentifier("sleep.start")
    }

    private var awakeCaption: String {
        guard let awake = model.awakeTime(at: now) else { return String(localized: "Naps and nights") }
        return awake < 60 ? String(localized: "Just woke up") : String(localized: "Awake \(DurationText.short(awake))")
    }
}

/// While the baby sleeps: tap the time to change when it started, "Woke up" to end it.
private struct AsleepRow: View {
    let model: SleepUIModel
    let sleep: SleepEntry
    @Environment(ReminderScheduler.self) private var reminders: ReminderScheduler?

    var body: some View {
        SleepRowLayout {
            Button {
                model.presentEdit(id: sleep.id)
            } label: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let asleep = sleep.duration(at: context.date)
                    let caption = caption(at: context.date)
                    SleepRowText(title: Text("Asleep \(DurationText.clock(asleep))"), caption: caption)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Asleep \(DurationText.spoken(asleep))")
                        .accessibilityValue(caption)
                }
            }
            .buttonStyle(PressableButtonStyle())
            .foregroundStyle(Color.primary)
            .accessibilityHint("Opens it to change the start time")
            .accessibilityIdentifier("sleep.timer")
        } action: {
            Button {
                model.wake()
            } label: {
                SleepActionLabel(title: "Woke up")
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityIdentifier("sleep.wake")
        }
        .background(NBColor.sleep.opacity(0.18), in: RoundedRectangle(cornerRadius: NBRadius.card, style: .continuous))
        .nbCardBackground()
        .overlay { SleepRowBorder() }
    }

    private func caption(at date: Date) -> String {
        guard let remindAt = reminders?.wakeUpTime(for: sleep) else {
            return String(localized: "Since \(sleep.startedAt.formatted(date: .omitted, time: .shortened))")
        }
        return date >= remindAt
            ? String(localized: "Time to wake up")
            : String(localized: "Reminder at \(remindAt.formatted(date: .omitted, time: .shortened))")
    }
}

/// Moon, text and action side by side, or stacked at the largest text sizes.
private struct SleepRowLayout<Info: View, Action: View>: View {
    @ViewBuilder let info: Info
    @ViewBuilder let action: Action
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NBSpacing.m))
            : AnyLayout(HStackLayout(spacing: NBSpacing.m))
        layout {
            info
                .frame(maxWidth: .infinity, alignment: .leading)
            action
        }
        .padding(.horizontal, NBSpacing.l)
        .padding(.vertical, NBSpacing.m)
    }
}

private struct SleepRowText: View {
    let title: Text
    let caption: String

    var body: some View {
        HStack(spacing: NBSpacing.m) {
            Image(systemName: SleepText.symbol)
                .font(.title2)
                .foregroundStyle(NBColor.sleepInk)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(.headline.monospacedDigit())
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(NBColor.secondaryText)
            }
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SleepActionLabel: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            // White on the light mode ink, near black on the pastel one in dark mode.
            .foregroundStyle(Color(light: 0xFFFFFF, dark: 0x0F0F12))
            .padding(.horizontal, NBSpacing.l)
            .frame(minHeight: NBLayout.minHitTarget)
            .background(NBColor.sleepInk, in: .capsule)
            .fixedSize(horizontal: true, vertical: false)
    }
}

/// The same outline as the round buttons above.
private struct SleepRowBorder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: NBRadius.card, style: .continuous)
            .strokeBorder(NBColor.sleep, lineWidth: 2)
    }
}

#Preview("Awake") {
    SleepTimerRow(model: .preview(), now: .now)
        .padding()
        .background(NBColor.canvas)
}

#Preview("Asleep") {
    SleepTimerRow(model: .preview(asleep: true), now: .now)
        .padding()
        .background(NBColor.canvas)
}
