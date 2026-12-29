//
//  PurchaseFlowTests.swift
//  Bible Crossword ChallengeTests
//
//  End-to-end purchase through the real StoreService → RevenueCat → StoreKit
//  pipeline, against a local StoreKit test session built from the same
//  Products.storekit the scheme uses. This is the check that a bought yearly
//  trial actually comes back as the "pro" entitlement — the one seam a build
//  can't prove by compiling.
//
//  Runs on the simulator only (SKTestSession needs the test environment), and
//  reaches RevenueCat's sandbox over the network: a failure here can mean the
//  entitlement mapping is broken OR that connectivity is absent — read the
//  outcome value before blaming the code.
//

import Testing
import StoreKit
import StoreKitTest
@testable import Bible_Crossword_Challenge

/// The scheme's StoreKit configuration, located from this file's own path
/// so the test needs no bundle-membership changes for the .storekit file.
nonisolated private let storeKitConfigurationURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // Bible Crossword ChallengeTests/
    .deletingLastPathComponent() // repo root
    .appendingPathComponent("Bible Crossword Challenge/Products.storekit")

/// Xcode Cloud runs tests on a machine without the repository.
nonisolated private let storeKitConfigurationAvailable =
    FileManager.default.fileExists(atPath: storeKitConfigurationURL.path)

@MainActor
@Suite(.serialized, .enabled(if: storeKitConfigurationAvailable, "Products.storekit not on disk (CI test machine)"))
struct PurchaseFlowTests {

    private static var configurationURL: URL { storeKitConfigurationURL }

    @Test func yearlyTrialPurchaseGrantsPremium() async throws {
        let session = try SKTestSession(contentsOf: Self.configurationURL)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()

        let store = StoreService(analytics: ConsoleAnalyticsService.shared)
        await store.refresh()
        let yearly = try #require(store.yearly, "yearly product should load from the current offering")

        let outcome = await store.purchase(yearly, source: "purchase-flow-test")

        #expect(outcome == .purchased(isTrial: true), "trial purchase should complete and be recognised as a trial")
        #expect(store.isPremium, "the pro entitlement should be active after purchase")
    }

    /// Apple's sheet fails with an unknown error, the shape every
    /// `store_problem` since 2026-12-24 arrived in.
    @Test func aStoreErrorIsLoggedWithApplesReasonAndKeepsTheTrial() async throws {
        let session = try SKTestSession(contentsOf: Self.configurationURL)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        let keys = ["trial.abandonedAt", "trial.abandonedPlanID", "trial.reofferShown"]
        keys.forEach(UserDefaults.standard.removeObject)
        defer { keys.forEach(UserDefaults.standard.removeObject) }

        let analytics = RecordingAnalytics()
        let store = StoreService(analytics: analytics)
        await store.refresh()
        let yearly = try #require(store.yearly, "yearly product should load from the current offering")
        try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)

        let outcome = await store.purchase(yearly, source: "purchase-flow-test")

        #expect(outcome == .failed(reason: "store_problem"))
        #expect(store.purchaseNotice?.title == "Purchase Didn't Finish")
        let failure = try #require(analytics.events.first { $0.name == "purchase_failed" })
        let detail = try #require(failure.parameters["detail"] as? String)
        #expect(detail != "none", "Apple's error should be under RevenueCat's: \(detail)")
        print("purchase_failed detail = \(detail)")
        #expect(UserDefaults.standard.string(forKey: "trial.abandonedPlanID") == StoreService.yearlyID)
    }
}

@MainActor
private final class RecordingAnalytics: AnalyticsService {
    private(set) var events: [AnalyticsEvent] = []
    func log(_ event: AnalyticsEvent) { events.append(event) }
}
