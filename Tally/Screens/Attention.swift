import SwiftUI
import TallyCore
import TallyLibrary

/// Everything waiting on the person: a yes-or-no question, things worth
/// knowing, and the offer of reminders.
struct NeedsAttention: View {
    let questions: [Plan]
    let notices: [Notice]
    let offersReminders: Bool
    let onAnswerReminders: () -> Void
    @State private var showsAll = false

    var body: some View {
        if questions.isEmpty == false || notices.isEmpty == false || offersReminders {
            PageSection(title: "Worth a look") {
                VStack(alignment: .leading, spacing: 6) {
                    QuestionPanel(questions: questions).padding(.vertical, 4)
                    let shown = showsAll || notices.count <= 4 ? notices : Array(notices.prefix(3))
                    Rows(items: shown, inset: NoticeRow.inset) { NoticeRow(notice: $0) }
                    if shown.count < notices.count { MoreButton(title: "Show all \(notices.count)") { showsAll = true } }
                    if offersReminders { ReminderOffer(onAnswer: onAnswerReminders) }
                }
            }
        }
    }
}

/// What was just taken off the list. Sits at the bottom of the screen, so it is
/// seen however far down the list the person is, and goes when they move on.
struct RemovedNote: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.undoManager) private var undo

    var body: some View {
        if let plan = store.removed {
            HStack(spacing: Theme.Spacing.row) {
                Text("\(plan.name) is off your list.").foregroundStyle(Theme.Colors.ink)
                Spacer(minLength: 0)
                Button("Undo") {
                    // Through the Edit menu's own undo when it's next there, so it isn't offered again.
                    if undo?.undoActionName == LibraryStore.undoName(for: plan) { undo?.undo() }
                    store.putBack(plan)
                }
                .buttonStyle(.tally)
            }
            .frame(maxWidth: Theme.Layout.contentWidth)
            .padding(.horizontal, Theme.Layout.margin)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Theme.Colors.ground)
            .overlay(alignment: .top) { Theme.Colors.hairline.frame(height: 1) }
            .transition(.opacity)
            .task(id: plan.id) {
                AccessibilityNotification.Announcement("\(plan.name) is off your list. There’s an Undo button at the bottom.").post()
                try? await Task.sleep(for: .seconds(10))
                if Task.isCancelled == false { store.forgetRemoved() }
            }
            // Removing one closes its page, and removing the last one goes back to the start. Neither is moving on.
            .onChange(of: [plan.id.uuidString, navigator.planID?.uuidString, navigator.screen.id]) { old, new in
                if old[0] == new[0], store.library.isEmpty == false { store.forgetRemoved() }
            }
        }
    }
}

struct MoreButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action).buttonStyle(.plain).foregroundStyle(Theme.Colors.coralText).padding(.vertical, 6).contentShape(.rect)
    }
}

// MARK: - Questions

/// One yes-or-no question at a time.
struct QuestionPanel: View {
    let questions: [Plan]
    @Environment(LibraryStore.self) private var store
    @Environment(\.undoManager) private var undo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let plan = questions.first {
            Question(plan: plan, remaining: questions.count) { isSubscription in
                withAnimation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion)) {
                    if isSubscription { store.change { $0.update(plan.id) { $0.decision = .kept } } } else { store.remove(plan.id, undo: undo) }
                }
            }
            .id(plan.id)
            .transition(.opacity)
        }
    }
}

private struct Question: View {
    let plan: Plan
    let remaining: Int
    let answer: (Bool) -> Void
    @Environment(Navigator.self) private var navigator
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                question
                Spacer(minLength: 12)
                buttons.fixedSize()
            }
            VStack(alignment: .leading, spacing: 14) {
                question
                buttons
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.panel)
        .background(Theme.Colors.panel, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    private var question: some View {
        Button { navigator.planID = plan.id } label: {
            HStack(spacing: 12) {
                ServiceIcon(plan, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Is \(plan.name) a subscription?").font(.headline).foregroundStyle(Theme.Colors.ink)
                    Text(detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("See the charges behind this")
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                yesOrNo.fixedSize()
                more
            }
            VStack(alignment: .leading, spacing: 10) {
                yesOrNo
                more
            }
        }
    }

    private var yesOrNo: some View {
        ButtonRow {
            Button("Yes") { answer(true) }.buttonStyle(.tallyMain)
            Button("No") { answer(false) }.buttonStyle(.tally)
        }
    }

    @ViewBuilder private var more: some View {
        if remaining > 1 { Text("\(remaining - 1) more after this").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft) }
    }

    private var detail: String {
        guard let detection = plan.detection else { return "" }
        let count = detection.chargeIDs.count
        let rhythm = "\(plan.amount.map { "\($0.money(plan.currency)) " } ?? "")\(plan.cadence.each)"
        let last = detection.lastDay.label(relativeTo: store.today)
        return count > 1 ? "\(rhythm), \(count) times so far. Last on \(last)." : "\(rhythm). Last on \(last)."
    }
}

// MARK: - Notices

struct NoticeRow: View {
    let notice: Notice
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let inset: CGFloat = 36

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { navigator.planID = notice.planID } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: notice.kind.icon).foregroundStyle(notice.kind.tint).frame(minWidth: 24, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.title).font(.body.weight(.medium)).foregroundStyle(Theme.Colors.ink)
                        Text(notice.detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
            }
            .buttonStyle(.row)
            Button {
                withAnimation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion)) { store.change { _ = $0.hiddenNotices.insert(notice.id) } }
            } label: {
                Image(systemName: "xmark").imageScale(.small).foregroundStyle(Theme.Colors.inkFaint).frame(minWidth: 36, minHeight: 36, alignment: .trailing).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide this")
            .help("Hide this")
        }
    }
}

private extension Notice.Kind {
    var icon: String {
        switch self {
        case .chargedAfterCancelling: "exclamationmark.triangle"
        case .trialEnding: "hourglass"
        case .paymentFailed: "creditcard.trianglebadge.exclamationmark"
        case .priceRise: "arrow.up.right"
        case .doubled: "square.on.square"
        case .yearlyRenewal: "calendar"
        }
    }

    var tint: Color {
        switch self {
        case .chargedAfterCancelling, .paymentFailed: Theme.Colors.destructive
        case .trialEnding, .priceRise: Theme.Colors.warning
        case .doubled, .yearlyRenewal: Theme.Colors.inkSoft
        }
    }
}

// MARK: - Reminders

/// Asks before the system does, so its question comes as no surprise.
private struct ReminderOffer: View {
    let onAnswer: () -> Void
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                offer
                Spacer(minLength: 8)
                buttons.fixedSize()
            }
            VStack(alignment: .leading, spacing: 10) {
                offer
                buttons.padding(.leading, NoticeRow.inset)
            }
        }
        .padding(.vertical, 10)
    }

    private var offer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "bell").foregroundStyle(Theme.Colors.inkSoft).frame(minWidth: 24, alignment: .leading)
            Text("Want a reminder two days before each charge?").foregroundStyle(Theme.Colors.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var buttons: some View {
        ButtonRow {
            Button("Remind me") { answer(true) }
            Button("Not now") { answer(false) }
        }
        .buttonStyle(.tally)
    }

    private func answer(_ wantsReminders: Bool) {
        onAnswer()
        Task {
            let isAllowed = wantsReminders ? await Reminders.askPermission() : false
            store.change { $0.settings.reminderDays = isAllowed ? $0.settings.reminderDays : nil }
        }
    }
}
