//
//  NaturalVoiceTip.swift
//  Bible Crossword Challenge
//
//  Read-aloud uses the best English voice installed on the phone, and most
//  phones only have Apple's basic voices, which sound robotic. An app can't
//  download a better voice or use Siri's, so after the first read-aloud in a
//  basic voice this tip names the Settings path once, beside the Listen
//  button. `ScriptureAudio.bestEnglishVoice` picks up the new voice on the
//  next Listen without any other change.
//

import SwiftUI
import TipKit

nonisolated struct NaturalVoiceTip: Tip {
    /// Set when a read-aloud session that spoke in a basic voice ends.
    @Parameter static var heardBasicVoice: Bool = false

    var title: Text {
        Text("Want a more natural voice?")
    }

    var message: Text? {
        Text("Download an Enhanced or Premium voice in Settings › Accessibility › Spoken Content › Voices.")
    }

    var rules: [Rule] {
        #Rule(Self.$heardBasicVoice) { $0 }
    }
}

extension NaturalVoiceTip {
    /// Called by `ScriptureAudio` when a read-aloud session ends. A session in
    /// a better voice means the player already has one, so the tip retires.
    static func readAloudEnded(usedBasicVoice: Bool) {
        if usedBasicVoice {
            heardBasicVoice = true
        } else {
            NaturalVoiceTip().invalidate(reason: .actionPerformed)
        }
    }
}
