import Foundation

/// What a business sells, which decides how much a repeat charge proves.
public enum ServiceKind: String, Sendable, Codable {
    /// Every charge is a subscription: Netflix, 1Password.
    case subscription
    /// Sells subscriptions and one-off purchases: Amazon, Uber, Steam.
    case mixed
    /// Metered or prepaid usage: API credits, cloud hosting.
    case usage
    /// Regular household bills: power, phone, insurance, rent.
    case bill
    /// Never a subscription: groceries, fuel, transfers.
    case spending
}

public struct Service: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let category: String
    public let kind: ServiceKind
    /// Usual monthly price range, used to tell a yearly charge from a monthly one.
    public let monthlyPrice: ClosedRange<Double>?
    public let domains: [String]
    /// A kind of business ("Insurance", "Dining") rather than one company.
    public let isGeneric: Bool
    public let manageURL: URL?
    let patterns: [String]
}

/// Looks businesses up by statement text, email domain or name.
public struct ServiceCatalog: Sendable {
    public static let standard = ServiceCatalog(table: serviceTable)

    public let services: [Service]
    /// In the table's order, for pickers.
    public var categories: [String] {
        var seen: Set<String> = []
        return services.map(\.category).filter { $0 != "Everyday spending" && seen.insert($0).inserted } + ["Other"]
    }
    private let byID: [String: Service]
    private let byName: [String: Service]
    /// Every way to write a service's own names, without spaces or punctuation.
    private let byWholeName: [String: Service]
    private let byDomain: [String: Service]
    /// The companies in a row about a kind of business, by every way to write them: `WM COM` is
    /// `WASTE MANAGEMENT`, and so is `WASTEMANAGEMENT`.
    private let companyBySpelling: [String: String]
    /// Names too short to search for inside other text, like `X`.
    private let exact: [String: Service]
    /// One-word patterns in order, for finding what a cut-off word began as.
    private let singleWords: [(word: Substring, service: Service)]
    /// Patterns keyed by their first word, longest first, so a lookup only
    /// tests patterns that could match.
    private let byFirstWord: [Substring: [(pattern: String, service: Service)]]

    init(table: String) {
        var services: [Service] = []
        var companies: [String: String] = [:]
        var category = "Other"
        for line in table.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("# ") {
                category = String(trimmed.dropFirst(2))
                continue
            }
            let fields = trimmed.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count >= 3, let kind = Self.kinds[fields[1]] else { continue }
            let price = fields.count > 4 ? fields[4].split(separator: "-").compactMap { Double($0) } : []
            let name = fields[0].trimmingCharacters(in: ["~"])
            services.append(Service(
                id: Self.identifier(for: name),
                name: name,
                category: category,
                kind: kind,
                monthlyPrice: price.count == 2 && price[0] <= price[1] ? price[0]...price[1] : nil,
                domains: fields.count > 3 ? fields[3].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } : [],
                isGeneric: fields[0].hasPrefix("~"),
                manageURL: fields.count > 5 && fields[5].isEmpty == false ? URL(string: "https://" + fields[5]) : nil,
                patterns: fields[2].split { ",;/".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }
                    .map { $0.hasPrefix("=") ? $0 : Descriptor.squash($0) }
            ))
            for company in fields[2].split(separator: ";").dropFirst().joined().split(separator: ",") {
                let spellings = company.split(separator: "/").map { Descriptor.squash(String($0).replacing("=", with: "")) }
                for spelling in spellings {
                    companies[spelling] = spellings[0]
                    companies[spelling.replacing(" ", with: "")] = spellings[0]
                }
            }
        }
        self.services = services
        companyBySpelling = companies
        byID = Dictionary(services.map { ($0.id, $0) }) { first, _ in first }
        byName = Dictionary(services.filter { $0.isGeneric == false }.map { (Descriptor.squash($0.name.uppercased()), $0) }) { first, _ in first }
        let owned = services.filter { $0.isGeneric == false && $0.kind != .spending }
        byWholeName = Dictionary(
            owned.map { (Self.plain($0.name), $0) } + owned.flatMap { service in service.patterns.map { (Self.plain($0), service) } }.filter { Self.owners.contains($0.0) == false }
        ) { first, _ in first }
        byDomain = Dictionary(services.flatMap { service in service.domains.map { ($0, service) } }) { first, _ in first }
        var index: [Substring: [(pattern: String, service: Service)]] = [:]
        var exact: [String: Service] = [:]
        for service in services {
            for pattern in service.patterns {
                if pattern.hasPrefix("=") {
                    exact[Descriptor.squash(String(pattern.dropFirst()))] = service
                    continue
                }
                guard let word = pattern.split(separator: " ").first else { continue }
                index[word, default: []].append((pattern, service))
            }
        }
        self.exact = exact
        singleWords = index.flatMap { word, entries in
            entries.filter { $0.pattern.split(separator: " ").count == 1 }.map { (word: word, service: $0.service) }
        }.sorted { $0.word < $1.word }
        byFirstWord = index.mapValues { $0.sorted { $0.pattern.count > $1.pattern.count } }
    }

    public func service(id: String) -> Service? { byID[id] }

    public func service(matching descriptor: Descriptor) -> Service? {
        if let service = exact[Descriptor.squash(descriptor.name.uppercased())] ?? match(in: descriptor.searchText) { return service }
        return matchTruncated(descriptor.searchText) ?? matchJoined(descriptor.searchText)
    }

    /// Matches free text such as an email's sender name or plan title.
    public func service(named text: String) -> Service? {
        exact[Descriptor.squash(text.uppercased())] ?? match(in: Descriptor.squash(text.uppercased()))
    }

    /// The company behind a bill, however it's written: "Nelnet loans" and `NELNET STUDENT LN` are both `NELNET`.
    public func company(named text: String) -> String? {
        let text = Descriptor.squash(text.uppercased())
        let found = companyBySpelling[text] ?? bestMatch(in: text) { companyBySpelling[$0] != nil }.flatMap { companyBySpelling[$0.pattern] }
        return found ?? text.split(separator: " ").lazy.compactMap { $0.count > 5 ? companyBySpelling[String($0)] : nil }.first
    }

    /// What a person typed. For them "Ring" is the one everybody knows. In a bank's
    /// line or an email it can be any shop, so only use this for their own words.
    public func service(typed name: String) -> Service? {
        service(named: name) ?? byName[Descriptor.squash(name.uppercased())]
    }

    /// The one that goes by exactly this name: "HBO", "nyt", "Harrys". Never a kind of business.
    public func service(exactly name: String) -> Service? { byWholeName[Self.plain(name)] }

    /// What someone typing this may be looking for. One with exactly that name comes first.
    public func search(_ text: String) -> [Service] {
        let exact = service(exactly: text)
        return [exact].compactMap(\.self) + services.filter { $0.isGeneric == false && $0.kind != .spending && $0.id != exact?.id && $0.name.localizedStandardContains(text) }
    }

    public func service(domain: String) -> Service? {
        var labels = domain.lowercased().split(separator: ".")
        while labels.count >= 2 {
            if let service = byDomain[labels.joined(separator: ".")] { return service }
            labels.removeFirst()
        }
        return nil
    }

    /// Banks cut long names short: `WEALTHFRO`, `MICROSOFT 36`.
    private func matchTruncated(_ text: String) -> Service? {
        guard let word = text.split(separator: " ").last(where: { $0.contains(where: \.isLetter) }), word.count >= 7 else { return nil }
        var low = singleWords.startIndex
        var high = singleWords.endIndex
        while low < high {
            let middle = (low + high) / 2
            if singleWords[middle].word < word { low = middle + 1 } else { high = middle }
        }
        let matches = singleWords[low...].prefix { $0.word.hasPrefix(word) }
        return Set(matches.map(\.service.id)).count == 1 ? matches.first?.service : nil
    }

    /// Small businesses run words together: `THEMECCAGYM`.
    private func matchJoined(_ text: String) -> Service? {
        for word in text.split(separator: " ") where word.count >= 6 {
            for (suffix, id) in Self.joinedSuffixes where word.hasSuffix(suffix) { return byID[id] }
        }
        return nil
    }

    private static let joinedSuffixes = [
        ("GYM", "gym"), ("FITNESS", "gym"), ("YOGA", "gym"), ("PILATES", "gym"), ("INSURANCE", "insurance"), ("THERAPY", "healthcare"), ("COUNSELING", "healthcare")
    ]

    private func match(in text: String) -> Service? { bestMatch(in: text)?.service }

    private func bestMatch(in text: String, where isWanted: (String) -> Bool = { _ in true }) -> (pattern: String, service: Service)? {
        var best: (pattern: String, service: Service)?
        for word in Set(text.split(separator: " ")) {
            for candidate in byFirstWord[word] ?? [] where candidate.pattern.count > (best?.pattern.count ?? 0) {
                if text.contains(candidate.pattern), isWanted(candidate.pattern) {
                    best = candidate
                    break
                }
            }
        }
        return best
    }

    private static let kinds: [String: ServiceKind] = [
        "sub": .subscription, "mixed": .mixed, "usage": .usage, "bill": .bill, "spend": .spending
    ]

    /// On statements for one product here, but the company sells more under that name.
    private static let owners: Set<String> = [
        "37SIGNALS", "ATLASSIAN", "AUTOMATTIC", "CONDENAST", "DOWJONES", "ELECTRONICARTS", "IWG", "LUMEN", "MACPAW", "MATCHGROUP", "METAPLATFORMS", "VOXMEDIA"
    ]

    private static func plain(_ name: String) -> String {
        name.uppercased().replacing("+", with: "PLUS").filter { $0.isLetter || $0.isNumber }
    }

    static func identifier(for name: String) -> String {
        name.lowercased().replacing("+", with: "-plus").split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
    }
}
