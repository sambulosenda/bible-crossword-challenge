//
//  PurchaseFailure.swift
//  Bible Crossword Challenge
//
//  What the app does with a purchase that ended in an error: what it logs,
//  what it tells the player, and whether the trial is worth offering again.
//  Pure functions over plain values, so they are testable without StoreKit;
//  `StoreService.purchase` is the only caller.
//
//  Why this exists: from 2026-12-24, 5 of the 9 people who pressed the buy
//  button got an error (0 of 80 in the ten weeks before). The log said only
//  `store_problem`, RevenueCat's name for a dozen different Apple errors, so
//  the cause couldn't be read from it.
//

import Foundation

enum PurchaseFailure {
    /// Apple's own error, as `domain:code` for each error nested under
    /// `error`, outermost first: "SKErrorDomain:0 > ASDServerErrorDomain:3532".
    ///
    /// Codes only, never the text. The text is localised and can carry
    /// account details; a domain and a number are neither.
    static func detail(for error: Error) -> String {
        var parts: [String] = []
        var next = (error as NSError).underlyingErrors.first
        while let current = next.map({ $0 as NSError }), parts.count < maxDepth {
            parts.append("\(current.domain):\(current.code)")
            next = current.underlyingErrors.first
        }
        return parts.isEmpty ? "none" : parts.joined(separator: " > ")
    }

    private static let maxDepth = 5

    /// Whether the player still wanted it and only the store got in the way,
    /// so `TrialReoffer` should ask once more. Not for a device that can't
    /// buy, an account that can't have the offer, or a sale that went through
    /// without unlocking: asking again fixes none of those.
    static func keepsTrialOffer(reason: String) -> Bool {
        ["store_problem", "network", "system", "unknown"].contains(reason)
    }

    /// Never says whether money moved. RevenueCat can't tell for a store
    /// problem, and a connection can drop after Apple has taken the payment.
    static func notice(reason: String) -> PurchaseNotice {
        switch reason {
        case "not_allowed":
            return .purchasesOff
        case "network":
            return PurchaseNotice(
                title: "No Connection",
                message: "Couldn't reach the App Store. Check your connection and try again."
            )
        default:
            return PurchaseNotice(
                title: "Purchase Didn't Finish",
                message: "The App Store had a problem, so Premium isn't on yet. Please try again.\n\nIf it keeps happening, check the payment method on your Apple Account. If you see a charge, tap Restore purchase in this app's Settings."
            )
        }
    }
}

extension PurchaseNotice {
    /// Screen Time or a managed device is blocking purchases. Trying again
    /// can't work, so this says where the switch is instead.
    static let purchasesOff = PurchaseNotice(
        title: "Purchases Are Turned Off",
        message: "This device isn't allowed to make purchases. You can change this in Settings › Screen Time › Content & Privacy Restrictions."
    )
}
