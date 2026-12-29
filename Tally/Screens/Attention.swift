import SwiftUI
import TallyCore
import TallyLibrary

/// Everything waiting on the person: a source that stopped working, a
/// yes-or-no question, things worth knowing, and one offer at a time.
struct NeedsAttention: View {
    let troubled: [Source]
    let questions: [Plan]
    let notices: [Notice]
    let offersSource: Bool
    let offersReminders: Bool
    let hideSourceOffer: () -> Void
    let onAnswerReminders: () -> Void
    @Environment(LibraryStore.self) private var store
    @State private var showsAll = false

    var isEmpty: Bool { troubled.isEmpty && questions.isEmpty && notices.isEmpty && offersSource == false && offersReminders == false }

    var body: some View {
        if isEmpty == false {
            PageSection(title: "Worth a look") {
                VStack(alignment: .leading, spacing: 4) {
                    Troubles(sources: troubled)
                    QuestionPanel(questions: questions).padding(.vertical, 6)
                    let shown = showsAll || notices.count <= 4 ? notices : Array(notices.prefix(3))
                    ForEach(shown) { notice in NoticeRow(notice: notice, plan: store.library.plans.first { $0.id == notice.planID }) }
                    if shown.count < notices.count { MoreButton(title: "Show all \(notices.count)") { showsAll = true } }
                    if offersSource { SourceOffer(onHide: hideSourceOffer) } else if offersReminders { ReminderOffer(onAnswer: onAnswerReminders) }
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

    var body: some View {
        if let plan = store.removed {
            HStack(spacing: Theme.Spacing.row) {
                ServiceIcon(plan, size: 30)
                Text("\(plan.name) is off your list.").font(Theme.Typography.rowTitle).foregroundStyle(Theme.Colors.ground)
                Spacer(minLength: 0)
                Button("Undo") { store.undoRemoval() }
                    .buttonStyle(.plain)
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Colors.coralOnInk)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 4)
                    .contentShape(.rect)
            }
            .padding(.leading, 12)
            .padding(.trailing, 16)
            .padding(.vertical, 6)
            .background(Theme.Colors.ink, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .frame(maxWidth: 520)
            .padding(.horizontal, Theme.Layout.margin)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let plan = questions.first {
            Question(plan: plan, remaining: questions.count) { isSubscription in
                withAnimation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion)) {
                    if isSubscription { store.change { $0.update(plan.id) { $0.decision = .kept } } } else { store.remove(plan.id) }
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
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            question
            HStack(spacing: 8) {
                Button { answer(true) } label: { Text("Yes").frame(maxWidth: .infinity) }.buttonStyle(.tallyMain)
                Button { answer(false) } label: { Text("No").frame(maxWidth: .infinity) }.buttonStyle(.tallyQuiet)
            }
            #if os(macOS)
            .frame(maxWidth: 300)
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.panel)
        .background(Theme.Colors.panel, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    private var question: some View {
        let line = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        return Button { navigator.open(plan, from: "question-\(plan.id)") } label: {
            line {
                ServiceIcon(plan, size: 52).growsIntoPage("question-\(plan.id)", corner: ServiceIcon.corner(52))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Is \(plan.name) a subscription?").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(Theme.Colors.ink)
                    Text(detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
                    let count = plan.detection?.chargeIDs.count ?? 0
                    if (2...TallyMarks.most).contains(count) { TallyMarks(count: count, height: 18).padding(.vertical, 7) }
                    if remaining > 1 { Text("\(remaining - 1) more after this").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("See the charges behind this")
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

/// Something worth knowing, on the icon of the service it is about. On that
/// service's own page the sign stands alone.
struct NoticeRow: View {
    let notice: Notice
    var plan: Plan?
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let inset: CGFloat = 60

    var body: some View {
        HStack(spacing: 4) {
            if let plan { Button { navigator.open(plan, from: notice.id) } label: { words }.buttonStyle(.row) } else { words }
            Button {
                withAnimation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion)) { store.change { _ = $0.hiddenNotices.insert(notice.id) } }
            } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.Colors.inkFaint).frame(minWidth: 40, minHeight: 44, alignment: .trailing).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide this")
            .help("Hide this")
        }
    }

    private var words: some View {
        HStack(spacing: 14) {
            if let plan {
                ServiceIcon(plan, size: 46).growsIntoPage(notice.id, corner: ServiceIcon.corner(46)).overlay(alignment: .bottomTrailing) { Sign(icon: notice.kind.icon, tint: notice.kind.tint, size: 22).padding(2.5).background(Theme.Colors.ground, in: .circle).offset(x: 8, y: 7) }
            } else {
                Sign(icon: notice.kind.icon, tint: notice.kind.tint, size: 46)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title).font(Theme.Typography.rowTitle).foregroundStyle(Theme.Colors.ink)
                Text(notice.detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9)
    }
}

/// A white symbol on a round spot of colour.
private struct Sign: View {
    let icon: String
    let tint: Color
    let size: CGFloat

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.5, weight: .heavy))
            .foregroundStyle(Theme.Colors.ground)
            .frame(width: size, height: size)
            .background(tint, in: .circle)
            .accessibilityHidden(true)
    }
}

private extension Notice.Kind {
    var icon: String {
        switch self {
        case .chargedAfterCancelling: "exclamationmark"
        case .trialEnding: "clock"
        case .paymentFailed: "xmark"
        case .priceRise: "arrow.up"
        case .doubled: "plus.square.on.square"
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

// MARK: - Sources and offers

/// A line with something to press, beside it or under it.
private struct Prompt<Buttons: View>: View {
    let icon: String
    var tint = Theme.Colors.inkSoft
    let text: String
    var detail: String?
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                words
                Spacer(minLength: 8)
                ButtonRow { buttons }.fixedSize()
            }
            VStack(alignment: .leading, spacing: 10) {
                words
                ButtonRow { buttons }.padding(.leading, NoticeRow.inset)
            }
        }
        .buttonStyle(.tally)
        .padding(.vertical, 10)
    }

    private var words: some View {
        HStack(spacing: 14) {
            Sign(icon: icon, tint: tint, size: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(text).font(Theme.Typography.rowTitle).foregroundStyle(Theme.Colors.ink)
                if let detail { Text(detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Mailboxes and banks Tally can't read, so new charges there go unseen, and what a bank wants the person to know.
struct Troubles: View {
    let sources: [Source]
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator

    var body: some View {
        ForEach(sources) { source in
            let isChecking = store.activity[source.id] != nil
            let isNotice = source.trouble == .notice
            Prompt(
                icon: isNotice ? "info" : "exclamationmark", tint: isNotice ? Theme.Colors.inkSoft : Theme.Colors.destructive,
                text: isNotice ? "About \(source.name)" : "Tally can’t check \(source.name)", detail: isChecking ? "Checking…" : source.problem
            ) {
                FixButton(source: source) { navigator.sheet = $0 }.disabled(isChecking)
            }
        }
    }
}

/// What helps with a source that has a problem.
struct FixButton: View {
    let source: Source
    let open: (Sheet) -> Void
    @Environment(LibraryStore.self) private var store

    var body: some View {
        #if os(macOS)
        if source.kind == .appleMail, source.trouble == .signIn {
            Button("Pick the folder…") { AppleMailFolder.ask() }
        } else if source.kind == .appleMail, source.trouble == .notice {
            Button("Open Mail") { AppleMailFolder.openMail() }
        } else {
            usual
        }
        #else
        usual
        #endif
    }

    @ViewBuilder private var usual: some View {
        if let sheet = Sheet.reconnect(source) { Button("Reconnect") { open(sheet) } } else { Button("Check again") { store.update([source.id]) } }
    }
}

private struct SourceOffer: View {
    let onHide: () -> Void
    @Environment(Navigator.self) private var navigator

    var body: some View {
        #if os(macOS)
        Prompt(icon: "envelope.fill", tint: Theme.Colors.coralText, text: "Tally can find the rest in Apple Mail.") {
            Button("Use Apple Mail") { AppleMailFolder.ask() }
            Button("Not now", action: onHide)
        }
        #else
        Prompt(icon: "envelope.fill", tint: Theme.Colors.coralText, text: "Connect your email and Tally finds the rest.") {
            Button("Connect") { navigator.sheet = .mail }
            Button("Not now", action: onHide)
        }
        #endif
    }
}

/// Asks before the system does, so its question comes as no surprise.
private struct ReminderOffer: View {
    let onAnswer: () -> Void
    @Environment(LibraryStore.self) private var store

    var body: some View {
        Prompt(icon: "bell.fill", tint: Theme.Colors.coralText, text: "Want a reminder two days before each charge?") {
            Button("Remind me") { answer(true) }
            Button("Not now") { answer(false) }
        }
    }

    private func answer(_ wantsReminders: Bool) {
        onAnswer()
        Task {
            let isAllowed = wantsReminders ? await Reminders.askPermission() : false
            store.change { $0.settings.reminderDays = isAllowed ? $0.settings.reminderDays : nil }
        }
    }
}
