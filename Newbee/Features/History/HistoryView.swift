import NewbeeKit
import NewbeeShared
import SwiftData
import SwiftUI

/// Every finished feed, breast and bottle (docs/UX_SPEC.md §3.6), plus pumping sessions and
/// sleep, as a day-grouped list or a month calendar of feeds (§3.5). One place for looking back,
/// like the history screens in Huckleberry and Apple Fitness.
///
/// In the list: tap or swipe right to edit, swipe left to delete (with confirmation and undo),
/// and filter by kind. Both modes can add a feed that wasn't timed.
struct HistoryView: View {
    enum Mode: Hashable {
        case list, calendar
    }

    @Environment(FeedingSessionUIModel.self) private var model: FeedingSessionUIModel?
    @Environment(BottleLogUIModel.self) private var bottleModel: BottleLogUIModel?
    @Environment(PumpLogUIModel.self) private var pumpModel: PumpLogUIModel?
    @Environment(SleepUIModel.self) private var sleepModel: SleepUIModel?
    @Query(FeedingSession.completedFeeds()) private var sessions: [FeedingSession]
    @Query(FeedingSession.completedPumps()) private var pumpSessions: [FeedingSession]
    @Query(SleepSession.finished()) private var sleepSessions: [SleepSession]

    @State private var mode: Mode = .list
    @State private var filter: FeedFilter = .all
    @State private var editing: EditTarget?
    @State private var pendingDelete: HistoryItem?
    /// The day picked in Calendar mode; new entries added there default to it.
    @State private var calendarDay: Date? = Calendar.current.startOfDay(for: .now)

    var body: some View {
        VStack(spacing: 0) {
            modePicker
            Group {
                switch mode {
                case .list: list
                case .calendar: CalendarView(selectedDay: $calendarDay)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .background(NBColor.canvas)
        // No title: the List | Calendar tabs and the tab bar already say where you are.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .onChange(of: mode) { _, mode in
            // The calendar opens on today, as before.
            if mode == .calendar { calendarDay = Calendar.current.startOfDay(for: .now) }
        }
        .sheet(item: $editing) { target in
            if let model {
                switch target {
                case .breast(let snapshot):
                    BreastFeedEditSheet(model: model, original: snapshot)
                case .newBreast(let endingAt):
                    BreastFeedEditSheet(model: model, original: nil, suggestedSide: model.controller.suggestedNextSide, now: endingAt)
                }
            }
        }
        .confirmationDialog(
            pendingDelete.map(deleteTitle) ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { item in
            Button("Delete", role: .destructive) { delete(item) }
        } message: { _ in
            Text("You can undo for a few seconds afterwards.")
        }
    }

    private var list: some View {
        let days = HistoryTimeline.days(
            feeds: sessions.compactMap(\.feedEntry),
            pumps: pumpSessions.compactMap(\.pumpEntry),
            sleeps: sleepSessions.map(\.sleepEntry),
            filter: filter
        )
        return List {
            if days.isEmpty {
                emptyState
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                ForEach(days) { day in
                    Section {
                        ForEach(day.items) { item in
                            rowView(item)
                        }
                    } header: {
                        Text(FeedText.dayTitle(day.day))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .textCase(nil)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Rows

    private func rowView(_ item: HistoryItem) -> some View {
        let canEdit = canEdit(item)
        return Button {
            edit(item)
        } label: {
            switch item {
            case .feed(let row): FeedRow(row: row)
            case .pump(let entry): PumpRow(entry: entry)
            case .sleep(let entry): SleepRow(entry: entry)
            }
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canEdit {
                // No `.destructive` role: with it, List animates the row away the moment the
                // button is tapped, then snaps it back while the confirmation is still up.
                // The row is removed for real once the delete is confirmed.
                Button("Delete", systemImage: "trash") { pendingDelete = item }
                    .tint(.red)
            }
        }
        .swipeActions(edge: .leading) {
            if canEdit {
                Button("Edit", systemImage: "pencil") { edit(item) }
                    .tint(NBColor.accent)
            }
        }
        .accessibilityHint(canEdit ? Text("Opens it to edit") : Text(""))
    }

    private func canEdit(_ item: HistoryItem) -> Bool {
        switch item {
        case .pump: pumpModel != nil
        case .sleep: sleepModel != nil
        case .feed(let row): row.entry.kind == .bottle ? bottleModel != nil : model != nil
        }
    }

    private func deleteTitle(_ item: HistoryItem) -> String {
        switch item {
        case .pump: String(localized: "Delete this pumping session?")
        case .sleep: String(localized: "Delete this sleep?")
        case .feed: String(localized: "Delete this feed?")
        }
    }

    private func edit(_ item: HistoryItem) {
        let entry: FeedEntry
        switch item {
        case .pump(let pump):
            pumpModel?.presentEdit(sessionID: pump.id)
            return
        case .sleep(let sleep):
            sleepModel?.presentEdit(id: sleep.id)
            return
        case .feed(let row):
            entry = row.entry
        }
        if entry.kind == .bottle {
            bottleModel?.presentEdit(sessionID: entry.id)
            return
        }
        guard let session = sessions.first(where: { $0.id == entry.id }) else { return }
        editing = .breast(session.sessionSnapshot)
    }

    /// Breastfeeds go through the session manager (keeps "last side" right); bottles through
    /// the bottle log; pumping and sleep through theirs. All offer undo.
    private func delete(_ item: HistoryItem) {
        let entry: FeedEntry
        switch item {
        case .pump(let pump):
            pumpModel?.delete(id: pump.id)
            return
        case .sleep(let sleep):
            sleepModel?.delete(id: sleep.id)
            return
        case .feed(let row):
            entry = row.entry
        }
        if entry.kind == .bottle {
            bottleModel?.delete(id: entry.id)
        } else {
            model?.deleteFeed(id: entry.id)
        }
    }

    // MARK: - Chrome

    private var modePicker: some View {
        Picker("View", selection: $mode) {
            Text("List").tag(Mode.list)
            Text("Calendar").tag(Mode.calendar)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("history.mode")
        .padding(.horizontal, NBSpacing.l)
        .padding(.vertical, NBSpacing.s)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if mode == .list {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button {
                        filter = .all
                    } label: {
                        if filter.isAll {
                            Label("Everything", systemImage: "checkmark")
                        } else {
                            Label("Everything", systemImage: "list.bullet")
                        }
                    }
                    .accessibilityIdentifier("history.filter.all")
                    Section("Show") {
                        ForEach(FeedFilter.kinds, id: \.rawValue) { kind in
                            Toggle(isOn: Binding(
                                get: { filter.contains(kind) },
                                set: { _ in filter.toggle(kind) }
                            )) {
                                Label {
                                    Text(Self.filterTitle(kind))
                                } icon: {
                                    Self.filterIcon(kind)
                                }
                            }
                            // The last kind left can't be turned off.
                            .disabled(filter == kind)
                        }
                    }
                } label: {
                    Label("Filter", systemImage: filter.isAll
                        ? "line.3.horizontal.decrease.circle"
                        : "line.3.horizontal.decrease.circle.fill")
                }
                // Keep the menu open so several kinds can be picked in one go.
                .menuActionDismissBehavior(.disabled)
                .accessibilityIdentifier("history.filter")
            }
        }
        if model != nil || bottleModel != nil || pumpModel != nil || sleepModel != nil {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model != nil {
                        Button { editing = .newBreast(endingAt: newEntryTime()) } label: {
                            Label { Text("Breastfeed") } icon: { Image(feedGlyph: .breastfeed) }
                        }
                    }
                    if let bottleModel {
                        Button { bottleModel.presentNew(at: newEntryTime()) } label: {
                            Label { Text("Bottle") } icon: { Image(feedGlyph: .bottle) }
                        }
                    }
                    if let pumpModel {
                        Button { pumpModel.presentNew(endingAt: newEntryTime()) } label: {
                            Label { Text("Pumping") } icon: { Image(feedGlyph: .pumping) }
                        }
                    }
                    // The calendar shows feeds only, so a sleep added there wouldn't appear.
                    if let sleepModel, mode == .list {
                        Button("Sleep", systemImage: SleepText.symbol) { sleepModel.presentNew() }
                    }
                } label: {
                    Label("Add feed", systemImage: "plus")
                }
            }
        }
    }

    /// Now, or in Calendar mode with another day selected, that day at the current time.
    private func newEntryTime() -> Date {
        ManualEntryTime.reference(onDay: mode == .calendar ? calendarDay : nil, now: .now)
    }

    @ViewBuilder
    private var emptyState: some View {
        if sessions.isEmpty && pumpSessions.isEmpty && sleepSessions.isEmpty {
            ContentUnavailableView(
                "Your feeds will appear here",
                systemImage: "list.bullet",
                description: Text("Finished breastfeeds, bottles, pumping sessions and sleep show up in this timeline, newest first.")
            )
        } else {
            ContentUnavailableView(
                emptyFilterTitle,
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text("Choose Everything in the filter menu to see every entry.")
            )
        }
    }
}

extension HistoryView {
    fileprivate var emptyFilterTitle: LocalizedStringKey {
        switch filter {
        case .bottle: "No bottle feeds yet"
        case .pump: "No pumping sessions yet"
        case .sleep: "No sleep yet"
        case .breast: "No breastfeeds yet"
        default: "Nothing matches this filter yet"
        }
    }

    fileprivate static func filterTitle(_ kind: FeedFilter) -> LocalizedStringKey {
        switch kind {
        case .breast: "Breastfeeds"
        case .bottle: "Bottles"
        case .sleep: "Sleep"
        default: "Pumping"
        }
    }

    fileprivate static func filterIcon(_ kind: FeedFilter) -> Image {
        switch kind {
        case .breast: Image(feedGlyph: .breastfeed)
        case .bottle: Image(feedGlyph: .bottle)
        case .sleep: Image(systemName: SleepText.symbol)
        default: Image(feedGlyph: .pumping)
        }
    }
}

/// What the edit sheet is showing.
private enum EditTarget: Identifiable {
    case breast(SessionSnapshot)
    case newBreast(endingAt: Date)

    var id: String {
        switch self {
        case .breast(let snapshot): snapshot.id.uuidString
        case .newBreast: "new-breast"
        }
    }
}

#Preview("With feeds") {
    let container = try! PersistenceController.makeContainer(.inMemory)
    HistoryPreviewData.insert(into: container.mainContext)
    return NavigationStack { HistoryView() }
        .modelContainer(container)
        .environment(FeedingSessionUIModel(controller: PreviewSessionController.idleFixture()))
        .environment(BottleLogUIModel.preview())
        .environment(PumpLogUIModel.preview())
        .environment(SleepUIModel.preview())
}

#Preview("Empty") {
    NavigationStack { HistoryView() }
        .modelContainer(try! PersistenceController.makeContainer(.inMemory))
        .environment(FeedingSessionUIModel(controller: PreviewSessionController.idleFixture()))
}

/// Sample feeds for previews: breastfeeds and bottles over the last two days.
@MainActor
enum HistoryPreviewData {
    static func insert(into context: ModelContext, now: Date = .now) {
        let hour: TimeInterval = 3_600
        for index in 0..<8 {
            let start = now.addingTimeInterval(-Double(index) * 2.75 * hour - hour)
            if index % 3 == 2 {
                let session = FeedingSession(kind: .bottle, status: .completed, startedAt: start, source: .manual)
                session.endedAt = start
                context.insert(session)
                let details = BottleDetails(contents: index % 2 == 0 ? .formula : .breastMilk, amountML: 90, enteredUnit: .milliliters)
                context.insert(details)
                session.bottle = details
            } else {
                let first: Side = index % 2 == 0 ? .left : .right
                let mid = start.addingTimeInterval(12 * 60)
                let end = mid.addingTimeInterval(9 * 60)
                let snapshot = SessionSnapshot(
                    status: .completed,
                    segments: [Segment(side: first, start: start, end: mid), Segment(side: first.opposite, start: mid, end: end)],
                    startedAt: start,
                    endedAt: end,
                    needsReview: index == 4,
                    notes: index == 0 ? "Sleepy, short latch" : ""
                )
                let session = FeedingSession(id: snapshot.id, kind: .breast, status: .completed, startedAt: start)
                context.insert(session)
                session.apply(snapshot, in: context)
            }
        }
        try? context.save()
    }
}
