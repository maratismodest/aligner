import Foundation
import FoundationModels
import Observation

@Generable
enum InsightKind: String {
    case praise
    case warning
    case tip
}

@Generable
struct WearInsight {
    let kind: InsightKind

    @Guide(description: "Under 6 words")
    let headline: String

    @Guide(description: "One or two sentences of specific, practical advice")
    let advice: String
}

@Generable
struct WearInsights {
    @Guide(description: "Most useful patterns, most important first", .count(2...3))
    let insights: [WearInsight]
}

/// One insight ready for display — streamed, finished or loaded from the cache.
struct InsightItem: Codable, Hashable {
    var kind: String?
    var headline: String
    var advice: String
}

/// Generates personal tips from `WearStats` with the on-device Apple Intelligence model.
@Observable
final class InsightsModel {
    enum Phase: Equatable {
        case idle
        case unavailable(String)
        /// The device can't run Apple Intelligence at all; the section is hidden.
        case unsupported
        case notEnoughData
        case generating
        case done
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var items: [InsightItem] = []

    private let model = SystemLanguageModel.default
    private static let cacheKey = "wearInsightsCache"

    private struct Cache: Codable {
        let facts: String
        let items: [InsightItem]
    }

    /// Shows cached tips if the statistics haven't changed, otherwise asks the model.
    func load(stats: WearStats, force: Bool = false) async {
        guard stats.hasEnoughData else {
            phase = .notEnoughData
            return
        }

        switch model.availability {
        case .available:
            break
        case .unavailable(.deviceNotEligible):
            phase = .unsupported
            return
        case .unavailable(.appleIntelligenceNotEnabled):
            phase = .unavailable(String(localized: "Turn on Apple Intelligence in Settings to get personal tips based on your habits."))
            return
        case .unavailable(.modelNotReady):
            phase = .unavailable(String(localized: "Apple Intelligence is getting ready. Personal tips will appear soon."))
            return
        case .unavailable:
            phase = .unavailable(String(localized: "Personal tips aren't available right now."))
            return
        }

        let language = responseLanguage
        let facts = stats.promptFacts + "\nLanguage: \(language)"
        if !force, let cache = loadCache(), cache.facts == facts {
            items = cache.items
            phase = .done
            return
        }

        phase = .generating
        items = []
        let session = LanguageModelSession {
            """
            You are a supportive orthodontic coach inside a clear aligner tracking app. \
            The user's wear statistics follow. Pick the 2 or 3 most useful patterns and turn each \
            into an encouraging, specific insight with practical advice. Praise real progress. \
            Use only facts from the statistics and never invent numbers. Don't give medical diagnoses. \
            Write in \(language).
            """
        }

        do {
            let stream = session.streamResponse(generating: WearInsights.self) {
                "My aligner statistics for the recent days:"
                stats.promptFacts
            }
            for try await snapshot in stream {
                // Each snapshot contains everything generated so far — replace, don't append.
                items = (snapshot.content.insights ?? []).compactMap { insight in
                    guard let headline = insight.headline else { return nil }
                    return InsightItem(kind: insight.kind?.rawValue, headline: headline, advice: insight.advice ?? "")
                }
            }
            phase = .done
            if !items.isEmpty {
                saveCache(Cache(facts: facts, items: items))
            }
        } catch is CancellationError {
            phase = .idle
        } catch let error as LanguageModelError {
            phase = .failed(message(for: error))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The device language if the model supports it, otherwise English.
    private var responseLanguage: String {
        let english = Locale(identifier: "en_US")
        guard model.supportsLocale(),
              let code = Locale.current.language.languageCode?.identifier,
              let name = english.localizedString(forLanguageCode: code)
        else { return "English" }
        return name
    }

    private func message(for error: LanguageModelError) -> String {
        switch error {
        case .guardrailViolation, .refusal:
            String(localized: "Couldn't create tips from this data.")
        case .rateLimited:
            String(localized: "Too many requests. Try again shortly.")
        case .unsupportedLanguageOrLocale:
            String(localized: "Personal tips aren't available in this language yet.")
        default:
            String(localized: "Couldn't create tips. Try again later.")
        }
    }

    private func loadCache() -> Cache? {
        guard let data = UserDefaults.standard.data(forKey: Self.cacheKey) else { return nil }
        return try? JSONDecoder().decode(Cache.self, from: data)
    }

    private func saveCache(_ cache: Cache) {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
    }
}
