import SwiftUI
import TallyCore
import TallyLibrary

/// Adds a subscription by hand, or corrects one Tally found.
struct PlanEditor: View {
    /// The plan as it was when the sheet opened. An update that lands meanwhile
    /// must not make an untouched price look like a correction.
    @State private var plan: Plan?
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var name: String
    @State private var amount: Decimal?
    @State private var currency: String
    @State private var cadence: Cadence
    @State private var nextDate: Date
    @State private var category: String
    @State private var isBill: Bool
    @State private var notes: String
    /// -2 follows the app setting, -1 is never.
    @State private var reminder: Int
    @State private var hasPickedCategory = false
    @State private var isDenied = false

    init(plan: Plan?) {
        _plan = State(initialValue: plan)
        _name = State(initialValue: plan?.name ?? "")
        _amount = State(initialValue: plan?.amount)
        _currency = State(initialValue: plan?.currency ?? Locale.current.currency?.identifier ?? "USD")
        _cadence = State(initialValue: plan?.cadence ?? .monthly)
        _nextDate = State(initialValue: (plan?.nextDay(on: .today()) ?? Day.today().adding(months: 1)).date())
        _category = State(initialValue: plan?.category ?? "Other")
        _isBill = State(initialValue: plan?.isBill ?? false)
        _notes = State(initialValue: plan?.edits.notes ?? "")
        _reminder = State(initialValue: plan?.edits.reminderDays ?? -2)
    }

    private var canSave: Bool {
        // An existing plan may still be missing its price.
        name.trimmingCharacters(in: .whitespaces).isEmpty == false && (amount.map { $0 > 0 } ?? (plan != nil && plan?.amount == nil))
    }

    private var isEnding: Bool { plan?.status(on: store.today) == .ending }

    var body: some View {
        OldSheetFrame(title: plan == nil ? "Add a subscription" : "Edit \(plan?.name ?? "")", action: plan == nil ? "Add" : "Save", isReady: canSave, perform: save) {
            HStack(spacing: 14) {
                ServiceTile(name: name.isEmpty ? "?" : name, serviceID: plan?.serviceID, size: 52)
                TextField("Name", text: $name, prompt: Text("Netflix, a gym, a newsletter…")).fieldStyle()
                    .onChange(of: name) { _, typed in
                        // Knowing the service saves picking its category.
                        guard plan == nil, hasPickedCategory == false else { return }
                        category = ServiceCatalog.standard.service(named: typed)?.category ?? "Other"
                    }
            }
            HStack(alignment: .top, spacing: 12) {
                Field("Price") {
                    TextField("Price", value: $amount, format: .number.precision(.fractionLength(0...2)), prompt: Text("0.00")).fieldStyle()
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #endif
                }
                Field("Currency") {
                    Picker("Currency", selection: $currency) {
                        ForEach(currencies, id: \.self) { Text($0).tag($0) }
                    }
                }
                #if os(iOS)
                .frame(width: 100)
                #endif
                Field("Billed") {
                    Picker("Billed", selection: $cadence) {
                        ForEach(Cadence.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
            #if os(macOS)
            HStack(alignment: .top, spacing: 12) {
                if hasDay { Field(dayLabel) { dayPicker } }
                Field("Category") { categoryPicker }
                Field("Reminder") { reminderPicker }
            }
            #else
            // Side by side, a long category leaves no room for the others.
            VStack(spacing: 8) {
                if hasDay { line(dayLabel) { dayPicker } }
                line("Category") { categoryPicker }
                line("Reminder") { reminderPicker }
            }
            #endif
            if isDenied, reminder >= 0 {
                ProblemText(Reminders.deniedText)
                if let url = Reminders.systemSettings { LinkButton(title: "Turn them on", systemImage: "arrow.up.right") { openURL(url) } }
            }
            Toggle("This is a regular bill, like rent or power", isOn: $isBill).font(.system(size: 13.5, weight: .medium)).padding(.trailing, 4)
            Field("Notes") { TextField("Notes", text: $notes, prompt: Text("Who shares it, which card, how to cancel…"), axis: .vertical).lineLimit(2...4).fieldStyle() }
        }
        .task { isDenied = await Reminders.isDenied() }
        .onReturn { Task { isDenied = await Reminders.isDenied() } }
    }

    #if os(iOS)
    private func line(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack {
            Text(label).font(.system(size: 13.5, weight: .medium)).accessibilityHidden(true)
            Spacer()
            content().labelsHidden().fixedSize()
        }
    }
    #endif

    private var hasDay: Bool { plan == nil || plan?.nextDay(on: store.today) != nil }
    private var dayLabel: String { isEnding ? "Last day" : "Next charge" }
    private var dayPicker: some View { DatePicker(dayLabel, selection: $nextDate, displayedComponents: .date) }

    private var categoryPicker: some View {
        Picker("Category", selection: Binding { category } set: { category = $0; hasPickedCategory = true }) {
            ForEach(categories, id: \.self) { Text($0).tag($0) }
        }
    }

    private var reminderPicker: some View {
        Picker("Reminder", selection: $reminder) {
            Text("As usual").tag(-2)
            Text("Never").tag(-1)
            Text("On the day").tag(0)
            ForEach([1, 2, 3, 7, 14], id: \.self) { Text($0 == 1 ? "1 day before" : "\($0) days before").tag($0) }
        }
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
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = Day(nextDate)
        if let plan {
            store.change { library in
                library.update(plan.id) { saved in
                    // Only what was changed counts as a correction. The rest keeps following the bank.
                    if name != plan.name { saved.edits.name = name }
                    if let amount, amount != plan.amount { (saved.edits.amount, saved.edits.amountSetOn) = (amount, store.today) }
                    if currency != plan.currency { saved.edits.currency = currency }
                    if cadence != plan.cadence { saved.edits.cadence = cadence }
                    if day != plan.nextDay(on: store.today), plan.nextDay(on: store.today) != nil {
                        if isEnding { saved.edits.endedOn = day } else { saved.edits.nextDay = day }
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
            var new = Plan(name: name, amount: amount ?? 0, currency: currency, cadence: cadence, nextDay: day, category: category, isBill: isBill, added: store.today)
            new.edits.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            new.edits.reminderDays = reminder == -2 ? nil : reminder
            store.changeAndFind { $0.add(new) }
        }
        if reminder >= 0, store.isSample == false {
            Task { if await Reminders.isUndecided(), await Reminders.askPermission() { await store.refreshReminders() } }
        }
        dismiss()
    }
}
