import Foundation
import FoundationModels
import TallyCore

/// Asks the model built into the Mac or iPhone about businesses Tally doesn't
/// know. Nothing leaves the device.
///
/// It is good at spelling out squashed names and picking a category. It also
/// thinks every shop sells subscriptions, so it gets no say in that.
public struct DeviceLookup: Sendable {
    @Generable
    struct Answer {
        @Guide(description: "The same words, split and capitalised the way the business writes its own name")
        var name: String
        @Guide(description: "The closest category", .anyOf(ServiceCatalog.standard.categories))
        var category: String
    }

    private let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)

    public init() {}

    public var isAvailable: Bool { model.isAvailable }

    public func identify(_ merchants: [(key: String, name: String)]) async -> [String: MerchantInsight] {
        var answers: [String: MerchantInsight] = [:]
        for merchant in merchants {
            guard isAvailable, Task.isCancelled == false else { break }
            let session = LanguageModelSession(model: model, instructions: """
                You read shortened business names from bank statements. Split run-together words and fix capitals. \
                Keep the same words; never replace them with a different company.
                """)
            guard let answer = try? await session.respond(
                to: "Name on the statement: \(merchant.name)", generating: Answer.self, options: GenerationOptions(sampling: .greedy)
            ).content else { continue }
            answers[merchant.key] = MerchantInsight(name: answer.name, category: answer.category, isSubscription: true, confidence: 0)
        }
        return answers
    }
}
