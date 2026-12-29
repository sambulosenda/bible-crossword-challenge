//
//  PurchaseFailureTests.swift
//  Bible Crossword ChallengeTests
//

import Foundation
import RevenueCat
import StoreKit
import Testing
@testable import Bible_Crossword_Challenge

struct PurchaseFailureTests {
    private func wrap(_ inner: NSError?, domain: String = "Outer", code: Int = 2) -> NSError {
        var info: [String: Any] = [NSLocalizedDescriptionKey: "someone@example.com could not pay"]
        info[NSUnderlyingErrorKey] = inner
        return NSError(domain: domain, code: code, userInfo: info)
    }

    @Test func detailNamesEveryNestedErrorInOrder() {
        let server = NSError(domain: "ASDServerErrorDomain", code: 3532)
        let sk = wrap(server, domain: SKErrorDomain, code: 0)
        let error = wrap(sk, domain: ErrorCode.errorDomain, code: ErrorCode.storeProblemError.rawValue)
        #expect(PurchaseFailure.detail(for: error) == "SKErrorDomain:0 > ASDServerErrorDomain:3532")
    }

    @Test func detailNeverCarriesTheText() {
        let error = wrap(wrap(nil, domain: "Inner", code: 7))
        #expect(PurchaseFailure.detail(for: error) == "Inner:7")
    }

    @Test func detailWithNothingUnderneathIsNone() {
        #expect(PurchaseFailure.detail(for: NSError(domain: "Outer", code: 1)) == "none")
    }

    @Test func detailStopsAtFiveErrors() {
        var error = NSError(domain: "D", code: 0)
        for code in 1...20 { error = wrap(error, domain: "D", code: code) }
        #expect(PurchaseFailure.detail(for: error).components(separatedBy: " > ").count == 5)
    }

    @Test(arguments: ["store_problem", "network", "system", "unknown"])
    func aStoreErrorKeepsTheTrialOnOffer(reason: String) {
        #expect(PurchaseFailure.keepsTrialOffer(reason: reason))
    }

    @Test(arguments: ["not_allowed", "ineligible_for_offer", "receipt_in_use", "product_unavailable", "entitlement_not_granted"])
    func anErrorAskingAgainCannotFixDoesNot(reason: String) {
        #expect(!PurchaseFailure.keepsTrialOffer(reason: reason))
    }

    @Test(arguments: ["store_problem", "network", "unknown", "not_allowed", "other"])
    func noNoticePromisesThereWasNoCharge(reason: String) {
        let message = PurchaseFailure.notice(reason: reason).message
        #expect(!message.contains("haven't been charged"))
        #expect(!message.contains("not been charged"))
    }

    @Test func aBlockedDeviceIsToldWhereTheSwitchIs() {
        #expect(PurchaseFailure.notice(reason: "not_allowed") == .purchasesOff)
    }
}
