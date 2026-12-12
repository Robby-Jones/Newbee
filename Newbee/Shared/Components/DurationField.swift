import NewbeeShared
import SwiftUI

/// A duration that can be set two ways: tap the row to open an hours-and-minutes wheel under it
/// (like the Timer app), or tap the value to type minutes on the number pad ("90" is 1 h 30 min).
///
/// Used by the Bottle, Pumping and past-breastfeed sheets so all three work the same. Values are
/// kept within `range`. Odd seconds from a timed feed are kept until the value is changed.
struct DurationField<RowLabel: View>: View {
    @Binding var seconds: TimeInterval
    /// Whether the wheel is showing. The parent owns it so it can keep only one wheel open.
    @Binding var isExpanded: Bool
    let range: ClosedRange<TimeInterval>
    /// Prefix for the row's accessibility identifiers: `<id>`, `<id>.minutes`, `<id>.wheel`.
    let accessibilityID: String
    @ViewBuilder let label: () -> RowLabel

    @FocusState private var isTyping: Bool
    /// What the value box shows: the formatted duration, or the digits being typed.
    @State private var text = ""

    private var minutes: Int { Int((seconds / 60).rounded()) }
    private var minMinutes: Int { Int((range.lowerBound / 60).rounded(.up)) }
    private var maxMinutes: Int { Int(range.upperBound / 60) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: NBSpacing.s) {
                Button(action: toggleWheel) {
                    HStack(spacing: NBSpacing.s) {
                        label()
                        Spacer(minLength: NBSpacing.s)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(DurationText.spoken(seconds))
                .accessibilityHint("Shows a wheel to set the time")
                .accessibilityIdentifier(accessibilityID)

                valueBox
            }
            if isExpanded {
                DurationWheel(seconds: $seconds, range: range)
                    .accessibilityIdentifier("\(accessibilityID).wheel")
                    .transition(.opacity)
            }
        }
        .onAppear { text = formatted }
        .onChange(of: seconds) {
            if !isTyping { text = formatted }
        }
        .onChange(of: isTyping) { _, typing in
            if typing {
                // Start empty so the first digit replaces the value; the current minutes show
                // as the prompt until then.
                text = ""
                withAnimation { isExpanded = false }
            } else {
                commit()
            }
        }
        .onChange(of: text) { _, new in
            guard isTyping else { return }
            liveUpdate(new)
        }
    }

    /// Looks like the date and time boxes above it: a grey rounded box, in the accent color while
    /// it's being edited.
    private var valueBox: some View {
        HStack(spacing: 2) {
            TextField("Minutes", text: $text, prompt: Text(String(minutes)))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .fixedSize()
                .focused($isTyping)
                .accessibilityLabel("Minutes")
                .accessibilityIdentifier("\(accessibilityID).minutes")
            if isTyping {
                Text("min")
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(isTyping || isExpanded ? NBColor.accent : Color.primary)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(.fill.tertiary, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        // The padding around the digits counts as tapping the box, without taking taps
        // from the field itself.
        .simultaneousGesture(TapGesture().onEnded { isTyping = true })
    }

    private var formatted: String { DurationText.short(seconds) }

    private func toggleWheel() {
        if isTyping { isTyping = false }
        withAnimation { isExpanded.toggle() }
    }

    /// Keeps only digits, caps at the maximum, and moves the value along as each digit is typed
    /// so the finish time and totals update right away.
    private func liveUpdate(_ new: String) {
        let digits = String(new.filter(\.isNumber).prefix(3))
        if let value = Int(digits), value > maxMinutes {
            text = String(maxMinutes)
            return
        }
        if digits != new {
            text = digits
            return
        }
        if let value = Int(digits), value >= minMinutes, value != minutes {
            seconds = TimeInterval(value * 60)
        }
    }

    /// Applies what was typed (raised to the minimum if too small), or keeps the value when the
    /// box was left empty.
    private func commit() {
        if let value = Int(text.filter(\.isNumber)) {
            let clamped = min(max(value, minMinutes), maxMinutes)
            if clamped != minutes { seconds = TimeInterval(clamped * 60) }
        }
        text = formatted
    }
}

/// Hours and minutes on two wheels, like the Timer app. Writes whole minutes within `range`.
struct DurationWheel: View {
    @Binding var seconds: TimeInterval
    let range: ClosedRange<TimeInterval>

    private var maxHours: Int { Int(range.upperBound / 3_600) }
    private var totalMinutes: Int { Int((seconds / 60).rounded()) }

    var body: some View {
        HStack(spacing: 0) {
            Picker("Hours", selection: Binding(
                get: { totalMinutes / 60 },
                set: { set(hours: $0, minutes: totalMinutes % 60) }
            )) {
                ForEach(0...maxHours, id: \.self) { hour in
                    Text("\(hour) h").tag(hour)
                }
            }
            Picker("Minutes", selection: Binding(
                get: { totalMinutes % 60 },
                set: { set(hours: totalMinutes / 60, minutes: $0) }
            )) {
                ForEach(0..<60, id: \.self) { minute in
                    Text("\(minute) min").tag(minute)
                }
            }
        }
        .pickerStyle(.wheel)
        .frame(height: 160)
    }

    private func set(hours: Int, minutes: Int) {
        let total = min(max(TimeInterval(hours * 3_600 + minutes * 60), range.lowerBound), range.upperBound)
        if Int((total / 60).rounded()) != totalMinutes { seconds = total }
    }
}

#Preview {
    @Previewable @State var seconds: TimeInterval = 15 * 60
    @Previewable @State var open = false
    Form {
        DurationField(seconds: $seconds, isExpanded: $open, range: 60...7_200, accessibilityID: "preview") {
            Text("How long")
        }
    }
    .keyboardDoneButton()
}
