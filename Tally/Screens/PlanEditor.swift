import SwiftUI
import TallyCore
import TallyLibrary

/// Adds a subscription by hand, or corrects one Tally found. Adding asks for as
/// little as it can, and offers what Tally left out.
struct PlanEditor: View {
    /// The plan as it was when the sheet opened. An update that lands meanwhile
    /// must not make an untouched price look like a correction.
    @State private var plan: Plan?
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.colorScheme) private var colorScheme
    @State private var name: String
    @State private var amount: Decimal?
    @State private var currency: String
    @State private var cadence: Cadence
    @State private var nextDate: Date
    /// One picked off the list may not have a day yet.
    @State private var knowsDay: Bool
    @State private var category: String
    @State private var isBill: Bool
    @State private var notes: String
    /// -2 follows the app setting, -1 is never.
    @State private var reminder: Int
    @State private var isDenied = false
    @State private var isSaved = false
    @FocusState private var isNaming: Bool
    /// Coral until there is a name. From then on it looks like the page it will be.
    @State private var field: Field

    init(plan: Plan?, name: String = "") {
        _plan = State(initialValue: plan)
        _name = State(initialValue: plan?.name ?? name)
        _amount = State(initialValue: plan?.amount)
        _currency = State(initialValue: plan?.currency ?? Locale.current.currency?.identifier ?? "USD")
        _cadence = State(initialValue: plan?.cadence ?? .monthly)
        _nextDate = State(initialValue: (plan?.nextDay(on: .today()) ?? Day.today().adding(months: 1)).date())
        _knowsDay = State(initialValue: plan == nil || plan?.nextDay(on: .today()) != nil)
        _category = State(initialValue: plan?.category ?? "Other")
        _isBill = State(initialValue: plan?.isBill ?? false)
        _notes = State(initialValue: plan?.edits.notes ?? "")
        _reminder = State(initialValue: plan?.edits.reminderDays ?? -2)
        _field = State(initialValue: plan.map { .of($0) } ?? (name.isEmpty ? .coral : .of(name: name, serviceID: ServiceCatalog.standard.service(typed: name)?.id)))
    }

    private var canSave: Bool {
        // An existing plan may still be missing its price.
        isNamed && (amount.map { $0 > 0 } ?? (plan != nil && plan?.amount == nil))
    }

    private var isNamed: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty == false }

    private var title: String { plan.map { "Edit \($0.name)" } ?? "Add a subscription" }

    private var isEnding: Bool { plan?.status(on: store.today) == .ending }

    var body: some View {
        SheetFrame(
            title: title, field: field, action: plan == nil ? "Add" : "Save", isReady: canSave, perform: save
        ) {
            identity
        } content: {
            // While typing, matches go right under the name, clear of a phone's keyboard.
            if plan == nil {
                if isNamed { LeftOut(search: name) } else {
                    Button("Pick several from a list…") { navigator.sheet = .picker }.rowButton().foregroundStyle(Theme.Colors.coralText).listRowBackground(Theme.Colors.row)
                }
            }
            Section {
                LabeledContent("Price") {
                    HStack(spacing: 8) {
                        TextField("Price", value: $amount, format: .number.precision(.fractionLength(0...2)), prompt: Text("0.00"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                        #if os(iOS)
                            .keyboardType(.decimalPad)
                        #endif
                        Picker("Currency", selection: $currency) { ForEach(currencies, id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize()
                    }
                }
                Picker("Billed", selection: $cadence) { ForEach(Cadence.allCases, id: \.self) { Text($0.title).tag($0) } }
                if knowsDay {
                    DatePicker(isEnding ? "Last day" : "Next charge", selection: $nextDate, displayedComponents: .date)
                } else if plan?.status(on: store.today) == .active {
                    Button("Add next charge…") { knowsDay = true }.rowButton().foregroundStyle(Theme.Colors.coralText)
                }
                if plan == nil { billToggle }
            }
            .listRowBackground(Theme.Colors.row)
            if plan != nil { rest } else if isNamed == false { LeftOut(search: "") }
        }
        // A moment after the key press: a phone's text field misses a colour that changes during one.
        .task(id: name) {
            try? await Task.sleep(for: .milliseconds(120))
            guard Task.isCancelled == false else { return }
            field = isNamed ? .of(name: name, serviceID: serviceID) : .coral
            #if os(macOS)
            // The cursor keeps the colour it had when typing began.
            if isNaming { (NSApp.keyWindow?.firstResponder as? NSTextView)?.insertionPointColor = NSColor(field.caret) }
            #endif
        }
        .task { isDenied = await Reminders.isDenied() }
        .onReturn { Task { isDenied = await Reminders.isDenied() } }
        .onAppear { isNaming = plan == nil }
    }

    /// The one on the statement stays, whatever it is called here.
    private var serviceID: String? {
        if let plan, name == plan.name { return plan.brandID }
        return plan?.serviceID ?? ServiceCatalog.standard.service(typed: name)?.id
    }

    /// The name, typed right onto the colour.
    private var identity: some View {
        HStack(spacing: 14) {
            if isNamed { ServiceMark(name: name, serviceID: serviceID, size: 38).foregroundStyle(field.mark).transition(.opacity) }
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: $name, prompt: Text(plan == nil ? "What is it?" : "Name").foregroundStyle(field.ink.opacity(0.8)))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .font(Theme.Typography.pageTitle)
                    .foregroundStyle(field.ink)
                    #if os(macOS)
                    .tint(field.caret)
                    // Selected text gets a lighter shade of that colour in the light and a darker one in the dark. White text needs the darker one.
                    .environment(\.colorScheme, field.scheme ?? colorScheme)
                    #endif
                    .focused($isNaming)
                if let line, hasRoom { Text(line).font(Theme.Typography.lead) }
            }
        }
        .frame(minHeight: hasRoom ? 64 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .animation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion), value: isNamed)
    }

    /// Not with large text or on a phone's side: the keyboard takes what is left.
    private var hasRoom: Bool { textSize.isAccessibilitySize == false && height != .compact }

    /// What it costs so far, or what Tally knows about it. Examples until there is a name.
    private var line: String? {
        if isNamed == false { return "Netflix, a gym, a newsletter…" }
        if let amount, amount > 0 { return "\(amount.money(currency)) \(cadence.each)" }
        return ServiceCatalog.standard.service(typed: name)?.category
    }

    private var billToggle: some View { Toggle("Bill, like rent or power", isOn: $isBill) }

    /// What only matters once it is on the list.
    private var rest: some View {
        Group {
            Section {
                Picker("Category", selection: $category) { ForEach(categories, id: \.self) { Text($0).tag($0) } }
                Picker("Reminder", selection: $reminder) {
                    Text("Default (\(Reminders.title(usualReminder).lowercased()))").tag(-2)
                    Text(Reminders.title(nil)).tag(-1)
                    ForEach([0, 1, 2, 3, 7, 14], id: \.self) { Text(Reminders.title($0)).tag($0) }
                }
                if isDenied, reminder >= 0 || (reminder == -2 && usualReminder != nil) {
                    ProblemText(Reminders.deniedText)
                    if let url = Reminders.systemSettings { Button("Allow notifications…") { openURL(url) }.rowButton().foregroundStyle(Theme.Colors.coralText) }
                }
                billToggle
            }
            Section { TextField("Notes", text: $notes, prompt: Text("Who shares it, which card, how to cancel…"), axis: .vertical).lineLimit(2...4) }
            if let plan {
                Button(plan.isManual ? "Delete" : "Not a subscription", role: .destructive) {
                    if navigator.planID == plan.id { navigator.planID = nil }
                    store.remove(plan.id)
                    dismiss()
                }
                .rowButton()
                .foregroundStyle(Theme.Colors.destructive)
            }
        }
        .listRowBackground(Theme.Colors.row)
    }

    private var usualReminder: Int? {
        Reminders.usual(isTrial: plan?.status(on: store.today) == .trial, isBill: isBill, cadence: cadence, settings: store.library.settings)
    }

    private var currencies: [String] {
        let common = ["USD", "CAD", "EUR", "GBP", "AUD", "NZD", "JPY", "CHF", "INR", "MXN", "BRL", "SEK", "NOK", "DKK", "SGD", "HKD", "ZAR"]
        return common.contains(currency) ? common : [currency] + common
    }

    private var categories: [String] {
        let known = ServiceCatalog.standard.categories
        return known.contains(category) ? known : [category] + known
    }

    private func save() {
        // A second Return while the sheet closes would add it twice.
        guard canSave, isSaved == false else { return }
        isSaved = true
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = Day(nextDate)
        if let plan {
            store.change { library in
                library.update(plan.id) { saved in
                    // Only what was changed counts as a correction. The rest keeps following the bank.
                    if name != plan.name { saved.edits.name = name }
                    if let amount, amount != plan.amount { (saved.edits.amount, saved.edits.amountSetOn) = (amount, store.today) }
                    // A price on one nothing was found for yet goes with what stands beside it.
                    let isPriced = plan.isManual && amount != nil
                    if currency != plan.currency || isPriced { saved.edits.currency = currency }
                    if cadence != plan.cadence || isPriced { saved.edits.cadence = cadence }
                    if day != plan.nextDay(on: store.today), knowsDay {
                        if isEnding { saved.end(on: day) } else { saved.edits.nextDay = day }
                    }
                    if category != plan.category { saved.edits.category = category }
                    if isBill != plan.isBill { saved.edits.isBill = isBill }
                    saved.edits.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    saved.edits.reminderDays = reminder == -2 ? nil : reminder
                    if saved.decision == .automatic { saved.decision = .kept }
                }
            }
        } else {
            store.leaveSample()
            let known = ServiceCatalog.standard.service(typed: name)?.category
            let new = Plan(name: name, amount: amount ?? 0, currency: currency, cadence: cadence, nextDay: day, category: known ?? "Other", isBill: isBill, added: store.today)
            store.changeAndFind { $0.add(new) }
        }
        if reminder >= 0, store.isSample == false {
            Task { if await Reminders.isUndecided(), await Reminders.askPermission() { await store.refreshReminders() } }
        }
        dismiss()
    }
}

/// Regular spending Tally didn't think was a subscription, and what the person
/// said no to. Typing a name narrows it down.
private struct LeftOut: View {
    let search: String
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var showsAll = false

    private struct Item: Identifiable {
        let id: String
        let name: String
        let detail: String
        let add: () async -> UUID?
    }

    private var items: [Item] {
        let asked = store.library.plans.filter { $0.isQuestion(on: store.today) }.map { keep($0, "Tally found this") }
        let refused = store.library.plans.filter { $0.decision == .dismissed }.map { keep($0, "You said no to this") }
        let skipped = store.library.leftOut.map { item in
            Item(id: item.id, name: item.name, detail: "\(item.reason), \(item.chargeCount) charges") { await store.keep(item) }
        }
        let typed = search.trimmingCharacters(in: .whitespaces)
        if typed.isEmpty { return refused + skipped }
        // Typing in what Tally is already asking about answers it, or it would be listed twice.
        return (asked + refused + skipped).filter { $0.name.localizedStandardContains(typed) }
    }

    private func keep(_ plan: Plan, _ detail: String) -> Item {
        Item(id: plan.id.uuidString, name: plan.name, detail: detail) {
            store.change { $0.update(plan.id) { $0.decision = .kept } }
            return plan.id
        }
    }

    var body: some View {
        let items = items
        let shown = showsAll || items.count <= 5 ? items : Array(items.prefix(4))
        if items.isEmpty == false {
            Section {
                ForEach(shown) { item in
                    Button { add(item) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.name).foregroundStyle(Theme.Colors.ink)
                                Text(item.detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
                            }
                            Spacer()
                            Image(systemName: "plus").foregroundStyle(Theme.Colors.coralText).accessibilityHidden(true)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Adds it to your list")
                }
                if shown.count < items.count { Button("Show all \(items.count)") { showsAll = true }.rowButton().foregroundStyle(Theme.Colors.coralText) }
            } header: {
                FormTitle("Or pick one Tally left out")
            }
            .listRowBackground(Theme.Colors.row)
        }
    }

    /// Opens it, because Tally may have had to guess how often it charges.
    private func add(_ item: Item) {
        dismiss()
        Task { if let id = await item.add() { navigator.planID = id } }
    }
}
