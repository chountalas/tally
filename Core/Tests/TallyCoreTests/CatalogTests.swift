import Testing
@testable import TallyCore

struct CatalogTests {
    @Test func tableIsWellFormed() {
        let catalog = ServiceCatalog.standard
        #expect(catalog.services.count > 300)
        #expect(Set(catalog.services.map(\.id)).count == catalog.services.count)
        #expect(catalog.services.allSatisfy { $0.manageURL?.host?.isEmpty != true })
    }

    @Test(arguments: [
        ("NETFLIX.COM 866-579-7172 CA", "Netflix"),
        ("RECURRING PAYMENT AUTHORIZED ON 05/12 SPOTIFY USA 877-7781161 NY", "Spotify"),
        ("PAYPAL *DISNEYPLUS 402-935-7733 CA", "Disney+"),
        ("CLAUDE.AI SUBSCRIPTION SAN FRANCISCO CA", "Claude"),
        ("OPENAI *CHATGPT SUBSCR", "ChatGPT"),
        ("GOOGLE *YouTubePremium g.co/helppay#", "YouTube Premium"),
        ("Audible*2B4QX8KP3 Amzn.com/billNJ", "Audible"),
        ("NYTIMES*NYTIMES DISC 800-698-4637 NY", "New York Times")
    ])
    func readsCrypticBankLines(line: String, service: String) {
        #expect(ServiceCatalog.standard.service(matching: Descriptor(line))?.name == service)
    }

    @Test func whereACardWasRunDoesNotSplitABusiness() {
        #expect(Descriptor("PADDLE.NET* LANTERN LONDON GBR").key == Descriptor("PADDLE.NET* LANTERN").key)
        #expect(Descriptor("LANTERN TOOLS AUSTIN TX").key == Descriptor("LANTERN TOOLS").key)
    }

    /// A bank line that only says "ring" can be any shop.
    @Test func aBareNameOnlyCountsWhenAPersonTypedIt() {
        #expect(ServiceCatalog.standard.service(typed: "Ring")?.name == "Ring")
        #expect(ServiceCatalog.standard.service(named: "Ring") == nil)
    }

    /// People don't type a service's name the way its logo does.
    @Test(arguments: [("dropbox", "Dropbox"), ("disney plus", "Disney+"), ("nyt", "New York Times"), ("Harrys", "Harry's"), ("HBO", "HBO Max"), ("Adobe Stock", nil), ("Geico", nil), ("Atlassian", nil)])
    func aWholeNameIsOneService(text: String, name: String?) {
        #expect(ServiceCatalog.standard.service(exactly: text)?.name == name)
    }

    /// Pressing Return in the picker takes the first one if it has exactly that name.
    @Test(arguments: [("GitHub", "GitHub"), ("Box", "Box"), ("disney plus", "Disney+"), ("nyt", "New York Times")])
    func searchingPutsTheExactNameFirst(text: String, name: String) {
        #expect(ServiceCatalog.standard.search(text).first?.name == name)
    }

    @Test func everyServiceIsKnownByItsOwnName() {
        let catalog = ServiceCatalog.standard
        let mistaken = catalog.services.filter { $0.isGeneric == false && $0.kind != .spending && catalog.service(exactly: $0.name)?.id != $0.id }
        #expect(mistaken.map(\.name) == [])
    }

    @Test(arguments: ["AMAZON MKTPL*2K8XY1AB3", "UBER *TRIP HELP.UBER.COM", "APPLE STORE #R123", "SHELL OIL 57444212"])
    func everydaySpendingIsNotASubscription(line: String) {
        #expect(ServiceCatalog.standard.service(matching: Descriptor(line))?.kind != .subscription)
    }
}
