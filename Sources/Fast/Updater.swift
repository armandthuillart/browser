import AppKit
import CoreText
import SwiftUI

// What is left of the updater in the fork: this build's version, and no
// feed. With no site, nothing is checked, and no crash, hang or feedback
// report goes anywhere.
enum Updater {
    nonisolated static let site: URL? = nil
    nonisolated static var system: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }
    nonisolated static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }
    nonisolated static var build: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }
}

// The pen's hand, kept for the stamps and welcome cards that write in it.
enum UpdateInk {

    /// Caveat, the hand the note is written in (Resources/Caveat.ttf, SIL
    /// OFL, THIRD_PARTY_NOTICES.md), from its one variable face; Bradley
    /// Hand, the Mac's own, in a build without it.
    private static let face: CTFontDescriptor? = {
        guard let url = Bundle.main.url(forResource: "Caveat", withExtension: "ttf"),
              let faces = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        return faces.first
    }()

    /// Also the hand on the notebook's card in Get to Know's chat (KnowCard).
    static func hand(_ size: CGFloat, weight: Double) -> CTFont {
        guard let face else { return CTFontCreateWithName("BradleyHandITCTT-Bold" as CFString, size, nil) }
        // The weight axis, 'wght', 400 to 700.
        let axis = NSNumber(value: 0x7767_6874 as UInt32)
        let described = CTFontDescriptorCreateCopyWithAttributes(face, [kCTFontVariationAttribute as String: [axis: NSNumber(value: weight)]] as CFDictionary)
        return CTFontCreateWithFontDescriptor(described, size, nil)
    }

    /// The Mac's accent, or Halloween's orange on October 31.
    static var pen: Color { Halloween.isDay() ? Color(red: 0.82, green: 0.34, blue: 0.05) : .accentColor }
}
