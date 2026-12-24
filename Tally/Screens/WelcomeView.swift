import SwiftUI

/// The first thing anyone sees: what Tally does and the ways to start.
struct WelcomeView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false
    @State private var hasOldList = OldVersion.hasList
    @State private var isErasing = false

    var body: some View {
        // A short window gets a tighter page, so the last ways to start stay in sight.
        ViewThatFits(in: .vertical) {
            page(isTight: false)
            ScrollView { page(isTight: true) }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center, for: .alignment)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(hasAppeared ? 1 : 0)
        .offset(y: hasAppeared ? 0 : 12)
        .onAppear { withAnimation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion)) { hasAppeared = true } }
    }

    private func page(isTight: Bool) -> some View {
        VStack(spacing: isTight ? 24 : 34) {
            VStack(spacing: isTight ? 14 : 18) {
                BrandMark(size: isTight ? 52 : 64)
                headline(isTight: isTight)
                Text("Tally reads your receipts and bank charges, works out what renews, and warns you before it does.")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: 440)
            }
            .multilineTextAlignment(.center)

            VStack(spacing: 12) {
                StartOption(
                    icon: "envelope.fill", title: "Connect your email", badge: "Best place to start",
                    detail: "Finds receipts, trials, price rises and cancellations. Names what’s behind Apple and PayPal charges."
                ) { navigator.sheet = .mail }
                StartOption(
                    icon: "building.columns.fill", title: "Connect your bank",
                    detail: "Sees every charge as it lands. Read-only, through SimpleFIN, which charges about $1.50 a month."
                ) { navigator.sheet = .bank }
                StartOption(
                    icon: "doc.fill", title: "Open a bank file",
                    detail: "Export your transactions from your bank’s site and open the file here. Free, but you update it yourself."
                ) { navigator.isPickingFile = true }
            }
            .frame(maxWidth: 560)

            HStack(spacing: 22) {
                LinkButton(title: "Look around with sample data", systemImage: "sparkles") { store.showSample() }
                LinkButton(title: "Type one in", systemImage: "square.and.pencil") { navigator.sheet = .newPlan }
            }

            VStack(spacing: 8) {
                if hasOldList {
                    Label("This version of Tally starts fresh. It doesn’t bring over the list from your old one.", systemImage: "info.circle.fill")
                        .foregroundStyle(Theme.Colors.textSecondary)
                    LinkButton(title: "Delete the old list", systemImage: "trash") { isErasing = true }
                        .confirmationDialog("Delete the list from your old version of Tally?", isPresented: $isErasing, titleVisibility: .visible) {
                            Button("Delete", role: .destructive, action: eraseOldList)
                        } message: {
                            Text("This can’t be undone.")
                        }
                        .padding(.bottom, 6)
                }
                Label("Everything stays on this device. Tally has no server and no account.", systemImage: "lock.fill")
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .font(.system(size: 12.5, weight: .medium))
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, isTight ? 28 : 56)
        .frame(maxWidth: .infinity)
    }

    private func headline(isTight: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            if isTight { Text("Find every subscription you’re paying for").lineLimit(1) }
            Text("Find every subscription\nyou’re paying for").lineLimit(2).minimumScaleFactor(0.7)
        }
        .font(Theme.Typography.rounded(isTight ? 36 : 40)).kerning(-1)
        .foregroundStyle(Theme.Colors.textPrimary)
    }

    private func eraseOldList() {
        do {
            try OldVersion.eraseList()
            hasOldList = false
        } catch {
            store.message = "Tally couldn’t delete the old list. \(error.localizedDescription)"
        }
    }
}

private struct StartOption: View {
    let icon: String
    let title: String
    var badge: String?
    let detail: String
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(badge == nil ? Theme.Colors.accent : Theme.Colors.onAccent)
                    .frame(width: 46, height: 46)
                    .background(badge == nil ? Theme.Colors.accentSoft : Theme.Colors.accent, in: .rect(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    let name = Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                    if let badge {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { name; TallyBadge(text: badge, kind: .soon) }
                            VStack(alignment: .leading, spacing: 5) { TallyBadge(text: badge, kind: .soon); name }
                        }
                    } else {
                        name
                    }
                    Text(detail).font(.system(size: 13.5)).foregroundStyle(Theme.Colors.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(isHovered ? Theme.Colors.accent : Theme.Colors.textTertiary)
                    .offset(x: isHovered && reduceMotion == false ? 3 : 0)
            }
            .padding(18)
            .listCard()
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.Colors.accent.opacity(isHovered ? 0.45 : badge == nil ? 0 : 0.25), lineWidth: 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .animation(Theme.Animation.whenAllowed(Theme.Animation.feedbackSmooth, reduceMotion: reduceMotion), value: isHovered)
    }
}
