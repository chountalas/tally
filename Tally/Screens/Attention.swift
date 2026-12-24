import SwiftUI
import TallyCore
import TallyLibrary

// MARK: - Questions

/// One yes-or-no question at a time, with the rest waiting behind it.
struct QuestionDeck: View {
    let questions: [Plan]
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let plan = questions.first {
            QuestionCard(plan: plan, remaining: questions.count) { decision in
                withAnimation(Theme.Animation.whenAllowed(Theme.Animation.tally(0.35), reduceMotion: reduceMotion)) {
                    store.change { $0.update(plan.id) { $0.decision = decision } }
                }
            }
            .id(plan.id)
            .transition(.asymmetric(insertion: .scale(scale: 0.97).combined(with: .opacity), removal: .move(edge: .trailing).combined(with: .opacity)))
            .background(alignment: .bottom) {
                // The edges of the cards underneath.
                ForEach(1..<min(questions.count, 3), id: \.self) { depth in
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .fill(Theme.Colors.bgCard)
                        .strokeBorder(Theme.Colors.accent.opacity(0.18), lineWidth: 1)
                        .padding(.horizontal, CGFloat(depth) * 12)
                        .offset(y: CGFloat(depth) * 7)
                        .zIndex(-Double(depth))
                }
            }
            .padding(.bottom, questions.count > 1 ? 12 : 0)
        }
    }
}

private struct QuestionCard: View {
    let plan: Plan
    let remaining: Int
    let answer: (Plan.Decision) -> Void
    @Environment(Navigator.self) private var navigator
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                question
                Spacer(minLength: 12)
                buttons
            }
            VStack(alignment: .leading, spacing: 16) {
                question
                buttons
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.Colors.bgCard, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.Colors.accent.opacity(0.4), lineWidth: 1) }
        .shadow(color: Theme.Colors.accent.opacity(0.12), radius: 18, y: 10)
    }

    private var question: some View {
        Button { navigator.planID = plan.id } label: {
            HStack(spacing: 14) {
                ServiceTile(plan, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Is \(plan.name) a subscription?").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                    Text(detail).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("See the charges behind this")
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if remaining > 1 {
                Text("\(remaining) to go").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.Colors.textTertiary).padding(.trailing, 4)
            }
            TallyActionButton(title: "No") { answer(.dismissed) }
            TallyActionButton(title: "Yes", kind: .primary) { answer(.kept) }
        }
        .fixedSize()
    }

    private var detail: String {
        guard let detection = plan.detection else { return "" }
        let count = detection.chargeIDs.count
        let price = plan.amount.map { $0.money(plan.currency) }
        let rhythm = "\(price.map { "\($0) " } ?? "")\(plan.cadence.each)"
        return count > 1 ? "\(rhythm), \(count) times so far. Last on \(detection.lastDay.label(relativeTo: store.today))."
            : "\(rhythm). Last on \(detection.lastDay.label(relativeTo: store.today))."
    }
}

// MARK: - Heads-ups

struct NoticeList: View {
    let notices: [Notice]
    @State private var showsAll = false

    var body: some View {
        if notices.isEmpty == false {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Worth a look") {
                    if notices.count > 3 { LinkButton(title: showsAll ? "Show fewer" : "Show all \(notices.count)", systemImage: showsAll ? "chevron.up" : "chevron.down") { showsAll.toggle() } }
                }
                VStack(spacing: 0) {
                    let shown = showsAll ? notices : Array(notices.prefix(3))
                    ForEach(shown) { notice in
                        NoticeRow(notice: notice)
                        if notice.id != shown.last?.id { RowDivider(inset: 66) }
                    }
                }
                .listCard()
            }
        }
    }
}

struct NoticeRow: View {
    let notice: Notice
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 14) {
            Button { navigator.planID = notice.planID } label: {
                HStack(spacing: 14) {
                    Image(systemName: notice.kind.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(notice.kind.tint)
                        .frame(width: 34, height: 34)
                        .background(notice.kind.tint.opacity(0.14), in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                        Text(notice.detail).font(.system(size: 13)).foregroundStyle(Theme.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button {
                withAnimation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion)) { store.change { _ = $0.hiddenNotices.insert(notice.id) } }
            } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.Colors.textTertiary)
                    .frame(width: 26, height: 26).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Hide this")
            .accessibilityLabel("Hide this")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(isHovered ? Theme.Colors.accent.opacity(0.04) : .clear)
        .onHover { isHovered = $0 }
    }
}

private extension Notice.Kind {
    var icon: String {
        switch self {
        case .chargedAfterCancelling: "exclamationmark.triangle.fill"
        case .trialEnding: "hourglass"
        case .paymentFailed: "creditcard.trianglebadge.exclamationmark"
        case .priceRise: "arrow.up.right"
        case .doubled: "square.on.square"
        case .yearlyRenewal: "calendar.badge.clock"
        }
    }

    var tint: Color {
        switch self {
        case .chargedAfterCancelling, .paymentFailed: Theme.Colors.destructive
        case .trialEnding, .priceRise: Theme.Colors.warning
        case .doubled, .yearlyRenewal: Theme.Colors.quietBlue
        }
    }
}
