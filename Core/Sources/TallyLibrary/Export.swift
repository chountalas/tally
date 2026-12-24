import Foundation
import TallyCore

public extension Library {
    /// A calendar file with one repeating entry per plan, for any calendar app.
    func calendarFile(on today: Day) -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Tally//Subscriptions//EN", "X-WR-CALNAME:Subscriptions"]
        let stamp = Date.now.formatted(.iso8601.dateSeparator(.omitted).timeSeparator(.omitted))
        for plan in plans where plan.isListed && [.active, .trial].contains(plan.status(on: today)) {
            guard let next = plan.nextDay(on: today) else { continue }
            let price = plan.amount.map { " \($0.formatted(.currency(code: plan.currency)))" } ?? ""
            lines += [
                "BEGIN:VEVENT", "UID:\(plan.id)@tally", "DTSTAMP:\(stamp)",
                "DTSTART;VALUE=DATE:\(next.compact)", "DTEND;VALUE=DATE:\(next.adding(days: 1).compact)",
                "SUMMARY:\(Self.calendarText(plan.name + price))", "RRULE:\(Self.repeatRule(for: plan))",
                "TRANSP:TRANSPARENT", "END:VEVENT"
            ]
        }
        return (lines + ["END:VCALENDAR", ""]).joined(separator: "\r\n")
    }

    /// A plan billed on the 31st moves to the last day of shorter months, which
    /// a plain monthly rule would skip.
    private static func repeatRule(for plan: Plan) -> String {
        guard let months = plan.cadence.months, let billingDay = plan.billingDay else { return "FREQ=WEEKLY;INTERVAL=\(plan.cadence.approximateDays / 7)" }
        let days = billingDay > 28 ? "BYMONTHDAY=\((28...billingDay).map(String.init).joined(separator: ","));BYSETPOS=-1" : "BYMONTHDAY=\(billingDay)"
        return "FREQ=MONTHLY;INTERVAL=\(months);\(days)"
    }

    private static func calendarText(_ text: String) -> String {
        text.onOneLine.replacing("\\", with: "\\\\").replacing(";", with: "\\;").replacing(",", with: "\\,")
    }

    /// The whole list as a spreadsheet.
    func spreadsheet(on today: Day) -> String {
        let rows = plans.filter(\.isListed).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map { plan in
            let status = plan.status(on: today)
            return [
                plan.name, plan.category, plan.isBill ? "Bill" : "Subscription", status.rawValue, plan.amount.map { "\($0)" } ?? "", plan.currency,
                plan.cadence.title, plan.nextDay(on: today)?.dashed ?? "", plan.amount == nil || status == .ended ? "" : "\(plan.yearlyAmount.rounded(to: 2))", plan.edits.notes
            ]
        }
        let heading = ["Name", "Category", "Kind", "Status", "Price", "Currency", "Billed", "Next charge", "Cost per year", "Notes"]
        return ([heading] + rows).map { $0.map(Self.spreadsheetCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes a cell, and stops names that start like a formula from running as one.
    private static func spreadsheetCell(_ text: String) -> String {
        let line = text.onOneLine
        // Looks past invisible characters, which a spreadsheet may drop.
        let first = line.unicodeScalars.first { $0.properties.generalCategory != .format }
        let safe = first.map { "=+-@＝＋－＠".unicodeScalars.contains($0) } == true ? "'" + line : line
        return "\"\(safe.replacing("\"", with: "\"\""))\""
    }
}

private extension String {
    /// Names come from emails and bank files. A line break or control character
    /// in one must not start a new row or calendar entry.
    var onOneLine: String {
        String(String.UnicodeScalarView(unicodeScalars.map { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: " "
            default: scalar
            }
        })).trimmingCharacters(in: .whitespaces)
    }
}

private extension Day {
    var dashed: String { String(format: "%04d-%02d-%02d", components.year, components.month, components.day) }
    var compact: String { dashed.replacing("-", with: "") }
}

extension Decimal {
    func rounded(to places: Int) -> Decimal {
        var (value, result) = (self, Decimal())
        NSDecimalRound(&result, &value, places, .plain)
        return result
    }
}
