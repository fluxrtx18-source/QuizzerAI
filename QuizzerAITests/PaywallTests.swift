import Testing
import Foundation
@testable import QuizzerAI

// MARK: - ProPlan Tests

@Suite("ProPlan")
struct ProPlanTests {

    // MARK: Display content

    @Test("All plans have non-empty display strings", arguments: ProPlan.allCases)
    func displayStringsNonEmpty(plan: ProPlan) {
        #expect(!plan.title.isEmpty)
        #expect(!plan.fallbackPrice.isEmpty)
        #expect(!plan.fallbackPricePerWeek.isEmpty)
    }

    @Test("Yearly plan has a fallback savings badge; weekly plan does not")
    func savingsBadgePresence() {
        #expect(ProPlan.yearly.fallbackSavingsBadge != nil)
        #expect(ProPlan.weekly.fallbackSavingsBadge == nil)
    }

    @Test("Fallback savings badge content contains '%'")
    func savingsBadgeFormat() throws {
        let badge = try #require(ProPlan.yearly.fallbackSavingsBadge)
        #expect(badge.contains("%"))
    }

    // MARK: Pricing logic

    @Test("All billing costs are positive", arguments: ProPlan.allCases)
    func billingCostPositive(plan: ProPlan) {
        #expect(plan.billingCost > 0)
    }

    @Test("Yearly weekly-equivalent is cheaper than weekly plan")
    func yearlyIsCheeperPerWeek() {
        #expect(ProPlan.yearly.weeklyEquivalent < ProPlan.weekly.weeklyEquivalent)
    }

    // MARK: Identifiable / CaseIterable

    @Test("Each plan ID matches its raw value", arguments: ProPlan.allCases)
    func idMatchesRawValue(plan: ProPlan) {
        #expect(plan.id == plan.rawValue)
    }

    @Test("ProPlan has exactly three cases")
    func exactlyCases() {
        #expect(ProPlan.allCases.count == 3)
    }
}

// MARK: - StoreError Tests

@Suite("StoreError")
struct StoreErrorTests {

    @Test("productNotFound provides a localizedDescription")
    func productNotFoundHasDescription() {
        let error: StoreError = .productNotFound
        #expect(!error.errorDescription!.isEmpty)
    }

    @Test("verificationFailed wraps underlying error description")
    func verificationFailedWrapsDescription() {
        struct SampleError: LocalizedError {
            var errorDescription: String? { "underlying issue" }
        }
        let error: StoreError = .verificationFailed(SampleError())
        let desc = error.errorDescription ?? ""
        #expect(!desc.isEmpty)
    }
}
