import NewbeeKit
import NewbeeShared
import SwiftUI

/// Adds a sleep that wasn't timed, or corrects one: when the baby fell asleep, when they woke (or
/// that they're still asleep) and notes. Also opens from the running timer on Home, to move its
/// start when the parent pressed Start a little late.
struct SleepEditSheet: View {
    let model: SleepUIModel

    @State private var draft: SleepDraft
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    init(model: SleepUIModel, draft: SleepDraft) {
        self.model = model
        _draft = State(initialValue: draft)
    }

    private var problems: [SleepValidationError] { model.log.problems(with: draft) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NBSpacing.l) {
                    timeCard
                    notesCard
                    if let problem = problems.first {
                        Label(SleepText.message(for: problem), systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(NBColor.destructive)
                            .accessibilityIdentifier("sleep.validation")
                    }
                    if draft.isEditing {
                        Button("Delete sleep", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity, minHeight: NBLayout.minHitTarget)
                    }
                }
                .padding(NBSpacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NBColor.canvas)
            .navigationTitle(draft.isEditing ? "Edit sleep" : "Log sleep")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.save(draft) { dismiss() }
                    }
                    .fontWeight(.semibold)
                    .tint(NBColor.accent)
                    .disabled(!problems.isEmpty)
                    .accessibilityIdentifier("sleep.save")
                }
            }
            .keyboardDoneButton()
            .confirmationDialog("Delete this sleep?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let id = draft.id { model.delete(id: id) }
                }
            }
        }
        .presentationDetents([.fraction(0.75), .large])
        .presentationDragIndicator(.visible)
    }

    private var timeCard: some View {
        Card {
            VStack(alignment: .leading, spacing: NBSpacing.m) {
                DatePicker("Fell asleep", selection: $draft.startedAt, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                    .accessibilityIdentifier("sleep.startTime")
                Divider()
                Toggle("Still asleep", isOn: stillAsleep.animation())
                    .accessibilityIdentifier("sleep.stillAsleep")
                if let end = draft.endedAt {
                    DatePicker(
                        "Woke up",
                        selection: Binding(get: { end }, set: { draft.endedAt = $0 }),
                        in: ...Date.now,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .accessibilityIdentifier("sleep.endTime")
                    Divider()
                    LabeledContent("Slept") {
                        Text(DurationText.short(end.timeIntervalSince(draft.startedAt)))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var stillAsleep: Binding<Bool> {
        Binding(
            get: { draft.endedAt == nil },
            set: { draft.endedAt = $0 ? nil : model.log.clock.now }
        )
    }

    private var notesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: NBSpacing.s) {
                Text("Notes")
                    .font(.headline)
                NotesEditor(
                    text: $draft.notes,
                    placeholder: "How did it go? Where, how they settled…",
                    tags: NotesEditor.sleepTags,
                    minLines: 3,
                    fieldIdentifier: "sleep.notes"
                )
            }
        }
    }
}

#Preview("Running") {
    let model = SleepUIModel.preview(asleep: true)
    Color.clear.sheet(isPresented: .constant(true)) {
        SleepEditSheet(model: model, draft: SleepDraft(startedAt: .now.addingTimeInterval(-2538), endedAt: nil))
    }
}
