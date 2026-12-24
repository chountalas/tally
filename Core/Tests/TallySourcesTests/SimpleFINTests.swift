import Foundation
import Testing
@testable import TallyCore
@testable import TallySources

@Test func bankDataBecomesMoneyOut() throws {
    let snapshot = try SimpleFINClient.decode(Data("""
    {"errlist": [{"code": "con.auth", "msg": "<b>Sign in</b> to Example Bank again"}],
     "connections": [{"conn_id": "C1", "name": "Example Bank"}],
     "accounts": [
       {"id": "A1", "name": "Checking", "conn_id": "C1", "currency": "USD", "balance": "1", "balance-date": 1, "transactions": [
         {"id": "T1", "posted": 1781524800, "amount": "-15.49", "description": "NETFLIX.COM", "payee": "Netflix"},
         {"id": "T2", "posted": 1781524800, "amount": "20.00", "description": "REFUND"},
         {"id": "T5", "posted": 1781524800, "amount": "-3.00", "description": null},
         {"id": "T3", "posted": 0, "pending": true, "amount": "-9.99", "description": "PENDING"}]},
       {"id": "A2", "name": "Miles", "conn_id": "C1", "currency": "https://example.com/miles", "balance": "1", "balance-date": 1,
        "transactions": [{"id": "T4", "posted": 1781524800, "amount": "-500", "description": "FLIGHT"}]}]}
    """.utf8))

    #expect(snapshot.notices == ["Sign in to Example Bank again", "1 transaction arrived in a form Tally can’t read."])
    #expect(snapshot.isComplete == false)
    #expect(snapshot.accounts.map(\.bank) == ["Example Bank", "Example Bank"])
    #expect(snapshot.charges.map(\.amount) == [Decimal(string: "15.49"), -20])
    #expect(snapshot.charges.first?.day == Day(2026, 6, 15))
}

@Test func onlySecureTokensAreUsed() async {
    let insecure = Data("http://example.com/claim/1".utf8).base64EncodedString()
    for token in ["", "not a token", insecure] {
        await #expect(throws: SimpleFINClient.Failure.badToken) { try await SimpleFINClient.claim(setupToken: token) }
    }
}
