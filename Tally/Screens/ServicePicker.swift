import SwiftUI
import TallyCore
import TallyLibrary
import TallySources

/// Picks subscriptions off a wall of logos, then asks what they cost. Nothing has to be connected for it.
struct ServicePicker: View {
    private struct Pick: Identifiable {
        var id: String
        let name: String
        var serviceID: String?
        var usualPrice: ClosedRange<Double>?
        var amount: Decimal?
        /// The one in the picture, when it isn't the person's own.
        var currency: String?
        /// Only what the person chose. The monthly it starts on is a guess, for a charge to correct.
        var cadence: Cadence?
        /// The picture has a price and doesn't say how often, so a yearly one would count every month.
        var asksHowOften = false
        /// Unknown until the person says. A made-up day would bring made-up reminders.
        var nextDate: Date?

        init(_ service: Service) {
            (id, name, serviceID, usualPrice) = (service.id, service.name, service.id, service.monthlyPrice)
        }

        init(typed name: String) {
            (id, self.name) = ("typed-\(name.lowercased())", name)
        }

        init(_ seen: SeenSubscription) {
            if let service = seen.serviceID.flatMap(ServiceCatalog.standard.service(id:)) { self.init(service) } else { self.init(typed: seen.name) }
            (amount, currency, cadence, nextDate) = (seen.amount, seen.currency, seen.cadence, seen.nextDay?.date())
            asksHowOften = seen.cadence == nil
        }

        var isMissingCadence: Bool { asksHowOften && cadence == nil && amount ?? 0 > 0 }
    }

    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var picks: [Pick] = []
    @State private var search = ""
    @State private var isPricing = false
    @State private var isSaved = false

    private let currency = Locale.current.currency?.identifier ?? "USD"
    private let isFromPicture: Bool
    /// Pictures it found nothing in.
    private let unread: Int
    private let leftOut: String?

    init() { (isFromPicture, unread, leftOut) = (false, 0, nil) }

    /// Starts from what a screenshot had in it.
    init(seen: SeenPicture, unread: Int) {
        (isFromPicture, self.unread, leftOut) = (true, unread, seen.leftOutNote)
        var picks = seen.subscriptions.map(Pick.init), ids: Set<String> = []
        // Two memberships on Patreon are two subscriptions.
        for index in picks.indices where ids.insert(picks[index].id).inserted == false { picks[index].id += "-\(index)" }
        _picks = State(initialValue: picks)
        _isPricing = State(initialValue: true)
    }

    var body: some View {
        SheetFrame(title: title, action: isPricing ? "Add \(picks.count)" : "Next", isReady: isReady, width: 620, perform: goOn) {
            VStack(alignment: .leading, spacing: 4) {
                SheetTitle(text: title)
                Text(line).font(Theme.Typography.lead).contentTransition(.numericText())
                if isPricing == false { SearchField(text: $search).onSubmit(pickFound).submitScope().padding(.top, 10) }
            }
        } content: {
            if isPricing { prices } else { wall }
        }
        #if os(macOS)
        .frame(height: 640)
        #endif
    }

    private var isReady: Bool { picks.isEmpty == false && (isPricing == false || picks.contains(where: \.isMissingCadence) == false) }

    private var title: String { isPricing ? isFromPicture ? "Is this right?" : "What do they cost?" : "What do you pay for?" }

    private var line: String {
        if isPricing, isFromPicture {
            let missed = unread == 0 ? "" : unread == 1 ? " It couldn’t find any in one of the pictures." : " It couldn’t find any in \(unread) of the pictures."
            let found = "Tally found \(picks.count == 1 ? "one" : "\(picks.count)") in your screenshot. Fix anything it got wrong.\(missed)"
            return [found, leftOut].compactMap(\.self).joined(separator: " ")
        }
        if isPricing { return "Skip what you don’t know. Your email or bank can fill it in later." }
        return picks.isEmpty ? "Tap everything you have." : "\(picks.count) picked."
    }

    private func goOn() {
        guard isReady else { return }
        if isPricing { save() } else { isPricing = true }
    }

    /// Return picks what has exactly this name. When it could mean something else, a tap decides.
    private func pickFound() {
        guard typed.isEmpty == false, let choice = known.map(Pick.init) ?? (found.isEmpty ? Pick(typed: typed) : nil), isListed(choice) == false else { return }
        if picks.contains(where: { $0.id == choice.id }) == false { picks.append(choice) }
        search = ""
    }

    // MARK: Picking

    private var typed: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var found: [Service] { ServiceCatalog.standard.search(typed) }

    /// The one with exactly the name that was typed.
    private var known: Service? { ServiceCatalog.standard.service(exactly: typed) }

    private var listed: Set<String> { store.ownLibrary.currentServices(on: store.today) }

    private func isListed(_ choice: Pick) -> Bool {
        choice.serviceID.map(listed.contains) ?? (store.ownLibrary.current(named: choice.name, on: store.today) != nil)
    }

    @ViewBuilder private var wall: some View {
        if typed.isEmpty {
            let listed = listed
            // Not what is in the list already.
            let offered = ServiceCatalog.standard.services.filter { $0.kind == .subscription && $0.isGeneric == false && listed.contains($0.id) == false }
            let popular = Self.popular.compactMap { name in offered.first { $0.name == name } }
            tiles("Popular", popular.map(Pick.init) + picks.filter { pick in offered.contains { $0.id == pick.id } == false })
            let rest = Dictionary(grouping: offered.filter { Self.popular.contains($0.name) == false }, by: \.category)
            ForEach(ServiceCatalog.standard.categories.filter { rest[$0] != nil }, id: \.self) { category in
                tiles(category, (rest[category] ?? []).map(Pick.init))
            }
        } else {
            let choices = found.map(Pick.init) + (known == nil ? [Pick(typed: typed)] : [])
            tiles(nil, choices, listed: Set(choices.filter(isListed).map(\.id)))
        }
    }

    private func tiles(_ title: String?, _ choices: [Pick], listed: Set<String> = []) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6, alignment: .top)], spacing: 14) {
                ForEach(choices) { choice in
                    Tile(
                        name: choice.name, serviceID: choice.serviceID, isPicked: picks.contains { $0.id == choice.id },
                        isListed: listed.contains(choice.id)
                    ) { pick(choice) }
                }
            }
            .padding(.vertical, 8)
        } header: {
            if let title { FormTitle(title) }
        }
        .listRowBackground(Theme.Colors.row)
    }

    /// Once to pick it, once more to put it back.
    private func pick(_ choice: Pick) {
        if picks.contains(where: { $0.id == choice.id }) { picks.removeAll { $0.id == choice.id } } else { picks.append(choice) }
    }

    // MARK: Prices

    @ViewBuilder private var prices: some View {
        Section {
            ForEach($picks) { $pick in
                VStack(spacing: 6) {
                    HStack(spacing: 12) {
                        ServiceIcon(name: pick.name, serviceID: pick.serviceID, size: 38)
                        Text(pick.name).font(Theme.Typography.rowTitle).foregroundStyle(Theme.Colors.ink).lineLimit(3)
                        Spacer(minLength: 8)
                        TextField("Price of \(pick.name)", value: $pick.amount, format: .number.precision(.fractionLength(0...2)), prompt: Text("0.00"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                        #if os(iOS)
                            .keyboardType(.decimalPad)
                        #endif
                        #if os(macOS)
                        howOften(of: $pick)
                        #endif
                    }
                    Group {
                        #if os(macOS)
                        HStack {
                            usualPrice(of: pick)
                            Spacer(minLength: 8)
                            nextCharge(of: $pick)
                        }
                        #else
                        // A phone is too narrow for all of it on one line.
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                usualPrice(of: pick)
                                Spacer(minLength: 8)
                                howOften(of: $pick)
                            }
                            nextCharge(of: $pick)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        #endif
                    }
                    .padding(.leading, 50)
                }
                .padding(.vertical, 4)
            }
        } footer: {
            Text("With a date, Tally reminds you before it charges.").font(.footnote).foregroundStyle(Theme.Colors.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
        }
        .listRowBackground(Theme.Colors.row)
        Button("Pick more…") { isPricing = false }.rowButton().foregroundStyle(Theme.Colors.coralText).listRowBackground(Theme.Colors.row)
    }

    private func howOften(of pick: Binding<Pick>) -> some View {
        let isAsking = pick.wrappedValue.asksHowOften && pick.wrappedValue.cadence == nil
        return Picker("How often \(pick.wrappedValue.name) charges", selection: Binding { pick.wrappedValue.cadence ?? (isAsking ? nil : .monthly) } set: { pick.wrappedValue.cadence = $0 }) {
            if isAsking { Text("How often?").tag(Cadence?.none) }
            ForEach(Cadence.allCases, id: \.self) { Text($0.title).tag(Cadence?.some($0)) }
        }
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder private func usualPrice(of pick: Pick) -> some View {
        if let usual = usual(pick) { Text(usual).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft) }
    }

    @ViewBuilder private func nextCharge(of pick: Binding<Pick>) -> some View {
        if let date = Binding(pick.nextDate) {
            HStack {
                Text("Next charge").font(Theme.Typography.detail).accessibilityHidden(true)
                DatePicker("Next charge of \(pick.wrappedValue.name)", selection: date, displayedComponents: .date).labelsHidden().fixedSize()
            }
        } else {
            Button("Add next charge…") { pick.wrappedValue.nextDate = (pick.wrappedValue.cadence ?? .monthly).next(after: store.today).date() }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.Colors.coralText)
                .accessibilityLabel("Add the next charge of \(pick.wrappedValue.name)")
        }
    }

    private func usual(_ pick: Pick) -> String? {
        if pick.isMissingCadence { return "Say how often it charges" }
        if let other = pick.currency, other != currency { return "Price in \(other)" }
        // The table's prices are in dollars.
        guard currency == "USD", let price = pick.usualPrice else { return nil }
        return "Usually \(Decimal(price.lowerBound).money(currency, rounded: true)) to \(Decimal(price.upperBound).money(currency, rounded: true)) a month"
    }

    private func save() {
        // A second Return while the sheet closes would add them twice.
        guard isSaved == false else { return }
        isSaved = true
        store.leaveSample()
        let plans = picks.map { pick in
            Plan(
                name: pick.name, amount: pick.amount.flatMap { $0 > 0 ? $0 : nil }, currency: pick.currency ?? currency, cadence: pick.cadence,
                nextDay: pick.nextDate.map { Day($0) }, added: store.today
            )
        }
        store.changeAndFind { $0.add(picked: plans, today: store.today) }
        navigator.go(to: .home)
        dismiss()
    }

    /// What most people have, so that a first list takes a few taps.
    private static let popular = [
        "Netflix", "Spotify", "Amazon Prime", "YouTube Premium", "Disney+", "Hulu", "HBO Max", "Apple Music", "iCloud+", "ChatGPT", "Claude", "Google One",
        "Microsoft 365", "Adobe", "Apple TV+", "Peacock", "Paramount+", "Apple One", "Audible", "PlayStation Plus", "Xbox Game Pass", "New York Times", "Dropbox",
        "1Password", "DashPass", "Uber One", "Instacart+", "Walmart+", "Costco membership", "Planet Fitness", "Strava", "Duolingo", "Canva", "Notion", "Patreon"
    ]
}

private struct Tile: View {
    let name: String
    let serviceID: String?
    let isPicked: Bool
    let isListed: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size: CGFloat = 54

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ServiceIcon(name: name, serviceID: serviceID, size: Self.size)
                    .padding(4)
                    .overlay { RoundedRectangle(cornerRadius: ServiceIcon.corner(Self.size) + 4, style: .continuous).strokeBorder(Theme.Colors.coral, lineWidth: 3).opacity(isPicked ? 1 : 0) }
                    .overlay(alignment: .bottomTrailing) {
                        if isPicked {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(Theme.Colors.onCoral)
                                .frame(width: 22, height: 22).background(Theme.Colors.coral, in: .circle).padding(2).background(Theme.Colors.row, in: .circle).offset(x: 6, y: 6)
                        }
                    }
                VStack(spacing: 1) {
                    Text(name).font(.system(.caption, design: .rounded, weight: .semibold)).foregroundStyle(Theme.Colors.ink).lineLimit(2)
                    if isListed { Text("On your list").font(.system(.caption2, design: .rounded)).foregroundStyle(Theme.Colors.inkSoft) }
                }
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .animation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion), value: isPicked)
        }
        .buttonStyle(.plain)
        .disabled(isListed)
        .accessibilityLabel(isListed ? "\(name), on your list" : name)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// A search field that belongs on a colour.
private struct SearchField: View {
    @Binding var text: String
    @Environment(\.field) private var field

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .bold)).accessibilityHidden(true)
            TextField("Search", text: $text, prompt: Text("Search, or type any name").foregroundStyle((field?.ink ?? Theme.Colors.ink).opacity(0.8)))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
            if text.isEmpty == false {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }.labelStyle(.iconOnly).buttonStyle(.plain)
            }
        }
        .foregroundStyle(field?.ink ?? Theme.Colors.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(field?.soft ?? Theme.Colors.panel, in: .capsule)
    }
}
