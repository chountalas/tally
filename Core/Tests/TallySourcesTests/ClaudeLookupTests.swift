import Foundation
import Testing
@testable import TallyCore
@testable import TallySources

@Test func onlyNamesAreSentAndAnswersAreMatchedByNumber() throws {
    let batch = [(key: "harlow finch", name: "Harlow And Finch"), (key: "nc", name: "Nc")]
    let body = try JSONSerialization.data(withJSONObject: ClaudeLookup.body(names: batch.map(\.name)))
    #expect(String(decoding: body, as: UTF8.self).contains("Harlow And Finch"))

    let answer = #"{\"businesses\":[{\"number\":1,\"name\":\"Harlow & Finch\",\"category\":\"Shopping\",\"sells\":\"purchases\"},{\"number\":2,\"name\":\"?\",\"category\":\"Other\",\"sells\":\"unknown\"},{\"number\":9,\"name\":\"X\",\"category\":\"Other\",\"sells\":\"both\"}]}"#
    let reply = Data("{\"stop_reason\":\"end_turn\",\"content\":[{\"type\":\"thinking\"},{\"type\":\"text\",\"text\":\"\(answer)\"}]}".utf8)
    let found = try ClaudeLookup.decode(reply, batch: batch)
    #expect(found["harlow finch"] == MerchantInsight(name: "Harlow & Finch", category: "Shopping", isSubscription: false, confidence: 0.9))
    #expect(found["nc"]?.name == "Nc")
    #expect(found["nc"]?.confidence == 0.01)
    #expect(found.count == 2)

    let refused = Data("{\"stop_reason\":\"refusal\",\"content\":[]}".utf8)
    #expect(throws: ClaudeLookup.Failure.unreadable) { try ClaudeLookup.decode(refused, batch: batch) }
}

/// Bank lines can carry the account a payment came from.
@Test func accountNumbersStayOnThisDevice() {
    #expect(ClaudeLookup.withoutNumbers("DE89370400440532013000 HARLOW FINCH REF 99812") == "HARLOW FINCH REF")
    #expect(ClaudeLookup.withoutNumbers("24 HOUR FITNESS 365") == "24 HOUR FITNESS 365")
}
