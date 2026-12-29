import CryptoKit
import Foundation
import TallyCore

/// The money movements in a file someone exported from their bank.
public struct Statement: Sendable, Equatable {
    public internal(set) var charges: [Charge] = []
    /// Lines that looked like transactions but had no readable date or amount.
    public internal(set) var unreadable = 0
    /// The balances on a printed statement account for every line.
    public internal(set) var isWhole = true

    public var days: ClosedRange<Day>? {
        guard let first = charges.map(\.day).min(), let last = charges.map(\.day).max() else { return nil }
        return first...last
    }
}

/// Reads bank exports without asking which column is which. Every bank lays
/// these out differently, so columns are worked out from their headings and
/// from what is in them.
public enum StatementReader {
    public enum Failure: LocalizedError, Equatable {
        case notAStatement, noCharges, noText, empty, unreadable, tooLarge

        public var errorDescription: String? {
            switch self {
            case .notAStatement: "Tally couldn’t find dates and amounts in that file. Export your transactions as CSV and try again."
            case .noCharges: "Tally couldn’t read the charges in that PDF. Export your transactions as CSV and try that instead."
            case .noText: "That PDF is a picture, and Tally can only read text. Download the statement from your bank’s website and try that instead."
            case .empty: "That file has no transactions in it."
            case .unreadable: "That file is damaged or password protected. Export your transactions as CSV and try that instead."
            case .tooLarge: "That file is too big. Export a shorter period and try again."
            }
        }
    }

    public static let mostBytes = 60_000_000
    static let mostCells = 5_000_000

    /// CSV, TSV, OFX, QFX, QBO and XLSX. Old `.xls` files are turned into CSV by the app first.
    public static func read(_ data: Data) throws -> Statement {
        guard data.count <= mostBytes else { throw Failure.tooLarge }
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            guard let statement = try Workbook.firstSheet(in: data, read: { try? read(rows: $0) }) else { throw Failure.notAStatement }
            return statement
        }
        let text = decode(data)
        if text.range(of: "<OFX>", options: .caseInsensitive) != nil { return try readOFX(text) }
        return try read(rows: try DelimitedText.rows(in: text))
    }

    private static func decode(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16) ?? ""
        }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
        return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    // MARK: Tables

    static func read(rows: [[String]]) throws -> Statement {
        let rows = rows.filter { row in row.contains { $0.allSatisfy(\.isWhitespace) == false } }
        guard rows.isEmpty == false else { throw Failure.empty }
        guard let layout = Layout(rows: rows) else { throw Failure.notAStatement }
        let body = rows.dropFirst(layout.firstRow)
        guard body.isEmpty == false else { throw Failure.empty }

        // Plenty to settle how a file writes dates and numbers, however long it is.
        let sample = body.prefix(1500)
        let order = DateOrder.inferred(from: sample.map { cell($0, layout.date) })
        let amounts = AmountStyle(samples: sample.flatMap { row in layout.amountColumns.map { cell(row, $0) } })
        var statement = Statement()
        var found: [(row: [String], day: Day, amount: Decimal, isSigned: Bool)] = []
        for row in body {
            guard let day = order.day(from: cell(row, layout.date)), let money = layout.money(in: row, style: amounts) else {
                // Totals have no date, and blank amounts are money coming in.
                // Neither is a loss, but a date that makes no sense is.
                let hasAmount = layout.amountColumns.contains { cell(row, $0).isEmpty == false }
                if hasAmount, cell(row, layout.date).contains(where: \.isNumber) { statement.unreadable += 1 }
                continue
            }
            found.append((row, day, money.amount, money.isSigned))
        }
        guard found.isEmpty == false else { throw Failure.notAStatement }

        let flips = found.contains { $0.isSigned == false } && spendingIsNegative(found.filter { $0.isSigned == false }.map { ($0.amount, layout.descriptor(in: $0.row)) })
        var counts: [String: Int] = [:]
        statement.charges = found.map { item in
            charge(
                day: item.day, amount: item.isSigned == false && flips ? -item.amount : item.amount,
                currency: layout.currency(in: item.row, style: amounts), descriptor: layout.descriptor(in: item.row), memo: layout.memo(in: item.row),
                category: layout.category.map { cell(item.row, $0) }, account: layout.account.map { masked(cell(item.row, $0)) } ?? "", counts: &counts
            )
        }
        return statement
    }

    /// Banks show spending as negative, many cards as positive. Businesses Tally
    /// knows settle it; otherwise there are always more purchases than deposits.
    private static func spendingIsNegative(_ rows: [(amount: Decimal, text: String)]) -> Bool {
        let known = rows.suffix(600).filter { ServiceCatalog.standard.service(matching: Descriptor($0.text)) != nil }
        for sample in [known, rows] {
            let below = sample.count { $0.amount < 0 }, above = sample.count { $0.amount > 0 }
            if below != above { return below > above }
        }
        return true
    }

    static func cell(_ row: [String], _ index: Int) -> String {
        row.indices.contains(index) ? row[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    /// "Visa 4500 1234 5678 9010" becomes "Visa •••• 9010". Tally only needs to
    /// tell accounts apart.
    static func masked(_ account: String) -> String {
        guard account.count(where: \.isNumber) > 4 else { return account }
        let name = account.split { $0.isLetter == false }.joined(separator: " ")
        return "\(name.isEmpty ? "" : name + " ")•••• \(String(account.filter(\.isNumber).suffix(4)))"
    }

    /// Two files that overlap give the same line the same id, so it counts once.
    static func charge(
        day: Day, amount: Decimal, currency: String, descriptor: String, memo: String?, category: String?, account: String, counts: inout [String: Int]
    ) -> Charge {
        let line = "\(day.number)|\(amount)|\(currency)|\(descriptor.lowercased())|\(account.lowercased())"
        counts[line, default: 0] += 1
        let digest = Data(SHA256.hash(data: Data("\(line)|\(counts[line] ?? 1)".utf8)).prefix(12)).base64EncodedString()
        return Charge(
            id: "file:\(digest)", day: day, amount: amount, currency: currency, descriptor: descriptor,
            memo: memo.flatMap { $0.isEmpty ? nil : $0 }, bankCategory: category.flatMap { $0.isEmpty ? nil : $0 }, account: account
        )
    }

    // MARK: OFX

    /// The format behind "Quicken" and "QuickBooks" downloads. Older versions
    /// never close their tags, so values are read up to the next one.
    static func readOFX(_ text: String) throws -> Statement {
        var statement = Statement()
        var counts: [String: Int] = [:]
        var (account, currency) = ("", Locale.current.currency?.identifier ?? "USD")
        var item: [String: String]?
        for piece in text.split(separator: "<").dropFirst() {
            guard let end = piece.firstIndex(of: ">") else { continue }
            let tag = piece[..<end].uppercased()
            let value = PlainText.decodeEntities(String(piece[piece.index(after: end)...])).trimmingCharacters(in: .whitespacesAndNewlines)
            switch tag {
            case "CURDEF" where value.count == 3: currency = value.uppercased()
            case "ACCTID": account = masked(value)
            case "STMTTRN": item = [:]
            case "/STMTTRN":
                guard let fields = item else { continue }
                item = nil
                let name = fields["NAME"] ?? fields["PAYEE"] ?? ""
                let words = name.isEmpty ? fields["MEMO"] ?? "" : name
                guard let day = DateOrder.monthFirst.day(from: String((fields["DTPOSTED"] ?? "").prefix(8))),
                      let amount = Decimal(string: (fields["TRNAMT"] ?? "").replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX")) else {
                    statement.unreadable += 1
                    continue
                }
                statement.charges.append(charge(
                    day: day, amount: -amount, currency: currency, descriptor: words,
                    memo: name.isEmpty ? nil : fields["MEMO"], category: nil, account: account, counts: &counts
                ))
            default:
                if item != nil, value.isEmpty == false, tag.hasPrefix("/") == false { item?[tag] = value }
            }
        }
        guard statement.charges.isEmpty == false else { throw Failure.empty }
        return statement
    }
}

/// Which column holds what.
private struct Layout {
    let date: Int
    /// One signed column (or one per currency), or separate columns for money
    /// out and money in.
    let amounts: [(column: Int, currency: String?)]
    let out: Int?
    let into: Int?
    let statementText: Int?
    let merchant: Int?
    let direction: Int?
    let category: Int?
    let account: Int?
    let currencyColumn: Int?
    let firstRow: Int
    let hasMinusSigns: Bool

    var amountColumns: [Int] { amounts.map(\.column) + [out, into].compactMap(\.self) }

    init?(rows: [[String]]) {
        let heading = rows.prefix(40).firstIndex { row in
            let names = row.map(Self.normalized)
            return names.count { $0.isEmpty == false } >= 3
                && names.contains { $0.contains("date") || $0 == "posted" || $0 == "datum" || $0 == "fecha" }
                && names.contains { Self.score($0, Self.amountNames + Self.outNames + Self.inNames) > 0 || Self.currencyCodes.contains($0) }
        }
        let names = heading.map { rows[$0].map(Self.normalized) } ?? []
        firstRow = heading.map { $0 + 1 } ?? 0
        let sample = Array(rows.dropFirst(firstRow).prefix(60))
        guard let width = sample.map(\.count).max(), width > 1 else { return nil }

        func share(_ column: Int, _ test: (String) -> Bool) -> Double {
            let values = sample.map { StatementReader.cell($0, column) }.filter { $0.isEmpty == false }
            return values.isEmpty ? 0 : Double(values.count(where: test)) / Double(values.count)
        }
        var taken: Set<Int> = []
        /// The best-named free column whose contents also fit.
        func pick(_ wanted: [String], where fits: (Int) -> Bool = { _ in true }) -> Int? {
            let best = names.indices.filter { taken.contains($0) == false && Self.score(names[$0], wanted) > 0 && fits($0) }
                .max { (Self.score(names[$0], wanted), -$0) < (Self.score(names[$1], wanted), -$1) }
            if let best { taken.insert(best) }
            return best
        }
        let isDate: (Int) -> Bool = { column in share(column) { DateOrder.dayFirst.day(from: $0) != nil || DateOrder.monthFirst.day(from: $0) != nil } > 0.6 }
        let isMoney: (Int) -> Bool = { column in share(column) { AmountStyle.looksLikeMoney($0) } > 0.8 }
        let isText: (Int) -> Bool = { column in share(column) { $0.contains(where: \.isLetter) } > 0.6 }

        guard let day = pick(["transaction date", "date of transaction", "trans date", "purchase date", "date", "posted date", "booking date", "posted", "datum", "fecha"], where: isDate)
            ?? (0..<width).first(where: { isDate($0) && names.isEmpty }) else { return nil }
        taken.insert(day)
        date = day

        // No headings, so look for columns of figures with cents. Two that take
        // turns being empty are money out and money in.
        let figures = names.isEmpty ? (0..<width).filter { column in taken.contains(column) == false && isMoney(column) && share(column) { $0.contains { ".,".contains($0) } } > 0.3 } : []
        let takeTurns = figures.count > 1 && sample.allSatisfy { StatementReader.cell($0, figures[0]).isEmpty != StatementReader.cell($0, figures[1]).isEmpty }
        out = takeTurns ? figures[0] : pick(Self.outNames, where: isMoney)
        into = takeTurns ? figures[1] : out == nil ? nil : pick(Self.inNames, where: isMoney)
        if out != nil {
            amounts = []
        } else if let column = pick(Self.amountNames, where: isMoney) {
            amounts = [(column, nil)]
        } else if let first = figures.first {
            amounts = [(first, nil)]
        } else {
            amounts = names.indices.filter { Self.currencyCodes.contains(names[$0]) && isMoney($0) }.map { ($0, names[$0].uppercased()) }
        }
        guard amounts.isEmpty == false || out != nil else { return nil }
        taken.formUnion(amounts.map(\.column))
        let columns = amounts.map(\.column)
        hasMinusSigns = rows.dropFirst(firstRow).contains { row in columns.contains { AmountStyle.isNegative(StatementReader.cell(row, $0)) } }

        currencyColumn = pick(["currency", "currency code"]) { column in share(column) { $0.count == 3 } > 0.8 }
        account = pick(["account name", "account", "card", "account number", "card no", "card number", "source"])
        category = pick(["category", "classification"], where: isText)
        direction = pick(["transaction type", "type", "debit credit", "credit debit", "dr cr", "cr dr", "direction", "indicator", "details", "transaction"]) { column in
            share(column) { Self.isMoneyOut($0) != nil } > 0.8
        }
        merchant = pick(["merchant", "merchant name", "payee", "counterparty", "vendor", "name"], where: isText)
        let textNames = ["original statement", "statement", "original description", "description", "details", "narrative", "particulars", "transaction", "text"]
        statementText = pick(merchant == nil ? textNames + ["memo", "reference"] : textNames, where: isText)
            ?? (merchant == nil ? (0..<width).filter { taken.contains($0) == false && isText($0) }.max { left, right in
                sample.reduce(0) { $0 + StatementReader.cell($1, left).count } < sample.reduce(0) { $0 + StatementReader.cell($1, right).count }
            } : nil)
        guard merchant != nil || statementText != nil else { return nil }
    }

    private static let currencyCodes: Set<String> = ["cad", "usd", "eur", "gbp", "aud", "nzd", "chf"]
    private static let amountNames = ["amount", "transaction amount", "net amount", "gross", "value", "total", "betrag", "importe", "montant", "charge", "charges", "payment"]
    private static let outNames = ["debit", "debits", "debit amount", "withdrawal", "withdrawals", "money out", "paid out", "spent", "outflow", "amount debit"]
    private static let inNames = ["credit", "credits", "credit amount", "deposit", "deposits", "money in", "paid in", "received", "inflow", "amount credit"]

    private static func normalized(_ heading: String) -> String {
        heading.lowercased().split { $0.isLetter == false && $0.isNumber == false }.joined(separator: " ")
    }

    /// 0 when a heading means something else, higher for closer matches and for
    /// names earlier in the list.
    private static func score(_ heading: String, _ wanted: [String]) -> Double {
        guard ["balance", "saldo"].contains(where: heading.contains) == false else { return 0 }
        let words = Set(heading.split(separator: " "))
        for (index, name) in wanted.enumerated() {
            let rank = 1 - Double(index) / 100
            if heading == name { return 1 + rank }
        }
        for (index, name) in wanted.enumerated() where Set(name.split(separator: " ")).isSubset(of: words) {
            return 1 - Double(index) / 100
        }
        return 0
    }

    private static func isMoneyOut(_ word: String) -> Bool? {
        switch normalized(word) {
        case "debit", "dr", "d", "sale", "purchase", "withdrawal", "fee", "out", "expense", "charge", "interest charge", "card payment", "direct debit": true
        case "credit", "cr", "c", "return", "refund", "payment", "deposit", "in", "income", "payment thank you", "adjustment": false
        default: nil
        }
    }

    /// Positive for money out. `isSigned` is false while the sign still has to
    /// be worked out from the whole file.
    func money(in row: [String], style: AmountStyle) -> (amount: Decimal, isSigned: Bool)? {
        if let out {
            if let spent = style.amount(from: StatementReader.cell(row, out)), spent != 0 { return (abs(spent), true) }
            guard let into, let received = style.amount(from: StatementReader.cell(row, into)) else { return nil }
            return (-abs(received), true)
        }
        guard let column = amountColumn(in: row), let value = style.amount(from: StatementReader.cell(row, column.column)) else { return nil }
        // "Debit 12.00" settles the sign when the numbers never have one.
        if hasMinusSigns == false, let direction, let isOut = Self.isMoneyOut(StatementReader.cell(row, direction)) {
            return (isOut ? value : -value, true)
        }
        return (value, false)
    }

    private func amountColumn(in row: [String]) -> (column: Int, currency: String?)? {
        amounts.first { StatementReader.cell(row, $0.column).isEmpty == false }
    }

    func descriptor(in row: [String]) -> String {
        let text = statementText.map { StatementReader.cell(row, $0) } ?? ""
        return text.isEmpty ? merchant.map { StatementReader.cell(row, $0) } ?? "" : text
    }

    func memo(in row: [String]) -> String? {
        merchant.map { StatementReader.cell(row, $0) }.flatMap { $0 == descriptor(in: row) ? nil : $0 }
    }

    func currency(in row: [String], style: AmountStyle) -> String {
        let code = currencyColumn.map { StatementReader.cell(row, $0).uppercased() } ?? amountColumn(in: row)?.currency ?? ""
        return code.count == 3 ? code : style.currency
    }
}

/// Day, month and year in whatever order the bank likes.
enum DateOrder {
    case monthFirst, dayFirst

    /// A 13 or higher gives the order away. Otherwise the order that keeps
    /// neighbouring lines close together is right, because statements are sorted.
    static func inferred(from values: [String]) -> DateOrder {
        let numbers = values.map { $0.split { $0.isNumber == false }.prefix(3).compactMap { Int($0) } }.filter { $0.count == 3 && $0[0] <= 31 }
        if numbers.contains(where: { $0[0] > 12 }) { return .dayFirst }
        if numbers.contains(where: { $0[1] > 12 }) { return .monthFirst }
        func spread(_ order: DateOrder) -> Int {
            let days = values.compactMap { order.day(from: $0) }
            return zip(days, days.dropFirst()).reduce(0) { $0 + abs($1.0 - $1.1) }
        }
        let (months, days) = (spread(.monthFirst), spread(.dayFirst))
        if months != days { return months < days ? .monthFirst : .dayFirst }
        let local = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current) ?? "M/d"
        return local.first == "d" ? .dayFirst : .monthFirst
    }

    func day(from text: String) -> Day? {
        guard text.count <= 40, text.first?.isLetter == true || text.first?.isNumber == true else { return nil }
        var numbers: [Substring] = []
        var month: Int?
        for run in Self.runs(in: text) {
            if run.first?.isNumber == true {
                numbers.append(run)
            } else if let index = Self.months.firstIndex(where: { run.lowercased().hasPrefix($0) }), month == nil {
                month = index + 1
            } else if Self.harmless.contains(run.lowercased()) == false, Self.weekdays.contains(where: { run.lowercased().hasPrefix($0) }) == false {
                return nil
            }
        }
        guard let first = numbers.first, let one = Int(first) else { return nil }
        if let month {
            guard numbers.count >= 2, let two = Int(numbers[1]) else { return nil }
            return first.count == 4 ? Self.valid(one, month, two) : Self.valid(Self.fullYear(numbers[1]), month, one)
        }
        if numbers.count <= 2, first.count == 8 { return Self.valid(one / 10_000, one / 100 % 100, one % 100) }
        // Excel keeps dates as days since 1900.
        if numbers.count <= 2, first.count == 5, text.contains(where: { $0.isNumber == false && $0 != "." }) == false, (20_000...80_000).contains(one) {
            return Day(number: one - 25_569)
        }
        guard numbers.count >= 3, let two = Int(numbers[1]), let three = Int(numbers[2]) else { return nil }
        if first.count == 4 { return Self.valid(one, two, three) }
        let year = Self.fullYear(numbers[2])
        return self == .monthFirst ? Self.valid(year, one, two) : Self.valid(year, two, one)
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let weekdays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    private static let harmless: Set<String> = ["t", "z", "am", "pm", "at", "st", "nd", "rd", "th", "utc", "gmt"]

    private static func runs(in text: String) -> [Substring] {
        var result: [Substring] = []
        var rest = text[...]
        while let first = rest.first {
            let run = first.isNumber ? rest.prefix(while: \.isNumber) : first.isLetter ? rest.prefix(while: \.isLetter) : nil
            if let run { result.append(run) }
            rest = rest.dropFirst(run?.count ?? 1)
        }
        return result
    }

    private static func fullYear(_ digits: Substring) -> Int {
        let year = Int(digits) ?? 0
        return digits.count == 2 ? (year < 70 ? 2000 : 1900) + year : year
    }

    private static func valid(_ year: Int, _ month: Int, _ day: Int) -> Day? {
        guard (1990...2100).contains(year), (1...12).contains(month), day >= 1, day <= Day.length(ofMonth: month, year: year) else { return nil }
        return Day(year, month, day)
    }
}

/// How one file writes its numbers.
struct AmountStyle {
    let usesDecimalComma: Bool
    let currency: String

    init(samples: [String]) {
        let numbers = samples.map { $0.filter { $0.isNumber || $0 == "," || $0 == "." } }
        let commas = numbers.count { $0.firstMatch(of: /,\d{1,2}$/) != nil }
        let dots = numbers.count { $0.firstMatch(of: /\.\d{1,2}$/) != nil }
        usesDecimalComma = commas > dots
        let home = Locale.current.currency?.identifier ?? "USD"
        let signs = ["€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR", "₩": "KRW"]
        currency = signs.first { sign, _ in samples.contains { $0.contains(sign) } }?.value ?? home
    }

    static func looksLikeMoney(_ text: String) -> Bool {
        guard text.contains(where: \.isNumber), text.count <= 24, text.contains(where: { "/:".contains($0) }) == false else { return false }
        let letters = text.filter(\.isLetter)
        guard letters.count <= 3, letters.allSatisfy(\.isUppercase) else { return false }
        // 2026-01-02 and 02.01.2026 are dates.
        let isDashed = text.split(separator: "-").count { $0.contains(where: \.isNumber) } > 1
        let dotted = text.split(separator: ".")
        return isDashed == false && (dotted.count == 3 && dotted[0].count <= 2 && dotted[1].count <= 2) == false
    }

    static func isNegative(_ text: String) -> Bool {
        text.contains("-") || text.contains("−") || text.contains("(") || text.uppercased().hasSuffix("DR")
    }

    func amount(from text: String) -> Decimal? {
        guard Self.looksLikeMoney(text) else { return nil }
        var digits = text.filter { $0.isNumber || $0 == "." || $0 == "," }
        digits = usesDecimalComma ? digits.replacing(".", with: "").replacing(",", with: ".") : digits.replacing(",", with: "")
        guard var value = Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        // Spreadsheets hand back 15.49 as 15.490000000000001.
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return Self.isNegative(text) ? -rounded : rounded
    }
}

/// Comma, semicolon, tab or pipe separated text with quoted cells.
enum DelimitedText {
    /// Longer than any real cell. A quote that is opened and never closed
    /// would hide every line after it.
    private static let longestCell = 20_000

    static func rows(in text: String) throws -> [[String]] {
        let separator = separator(in: text)
        var rows: [[String]] = []
        var (row, cell): ([String], [UInt8]) = ([], [])
        var (isQuoted, isBlank) = (false, true)
        var cells = 0
        let bytes = Array(text.utf8)
        var index = 0
        func endCell() {
            row.append(String(decoding: cell, as: UTF8.self))
            (cell, isBlank) = ([], true)
            cells += 1
        }
        func endRow() {
            if row.isEmpty, cell.isEmpty {
                isBlank = true
                return
            }
            endCell()
            rows.append(row)
            row = []
        }
        while index < bytes.count {
            guard cells <= StatementReader.mostCells else { throw StatementReader.Failure.tooLarge }
            guard cell.count <= longestCell else { throw StatementReader.Failure.unreadable }
            let byte = bytes[index]
            if isQuoted {
                if byte != UInt8(ascii: "\"") {
                    cell.append(byte)
                } else if index + 1 < bytes.count, bytes[index + 1] == byte {
                    cell.append(byte)
                    index += 1
                } else {
                    isQuoted = false
                }
            } else if byte == UInt8(ascii: "\""), isBlank {
                (cell, isQuoted, isBlank) = ([], true, false)
            } else if byte == separator {
                endCell()
            } else if byte == 0x0A || byte == 0x0D {
                if byte == 0x0D, index + 1 < bytes.count, bytes[index + 1] == 0x0A { index += 1 }
                endRow()
            } else {
                cell.append(byte)
                if byte != 0x20 { isBlank = false }
            }
            index += 1
        }
        guard isQuoted == false else { throw StatementReader.Failure.unreadable }
        endRow()
        return rows
    }

    /// The one that splits the most lines the same way.
    private static func separator(in text: String) -> UInt8 {
        let lines = text.prefix(20_000).split(whereSeparator: \.isNewline).prefix(40)
        let scored = [",", ";", "\t", "|"].map { mark -> (mark: Character, score: Int) in
            let counts = lines.map { line in line.count { String($0) == mark } }.filter { $0 > 0 }
            let common = Dictionary(counts.map { ($0, 1) }, uniquingKeysWith: +).max { ($0.value, $0.key) < ($1.value, $1.key) }
            return (Character(mark), (common?.value ?? 0) * 10 + min(common?.key ?? 0, 9))
        }
        return scored.max { $0.score < $1.score }?.mark.asciiValue ?? UInt8(ascii: ",")
    }
}
