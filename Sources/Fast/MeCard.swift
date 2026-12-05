import Contacts
import Foundation

// Your own card in Contacts, for the profile.

enum MeCard {
    /// Your card's facts for the profile (Profile): the name, the company,
    /// the job title, the links and social profiles, where you live. Only
    /// asks for Contacts when `ask`; otherwise nothing without a yes given
    /// before. Hears nil when there is no card.
    static func profile(ask: Bool, _ done: @escaping ([String: String]?) -> Void) {
        guard ask || allowed else { return done(nil) }
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { ok, _ in
            guard ok else { return DispatchQueue.main.async { done(nil) } }
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactJobTitleKey,
                        CNContactUrlAddressesKey, CNContactSocialProfilesKey, CNContactPostalAddressesKey] as [CNKeyDescriptor]
            guard let me = try? store.unifiedMeContactWithKeys(toFetch: keys) else { return DispatchQueue.main.async { done(nil) } }
            var found: [String: String] = [:]
            let name = [me.givenName, me.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            if !name.isEmpty { found["name"] = name }
            if !me.organizationName.isEmpty { found["company"] = me.organizationName }
            if !me.jobTitle.isEmpty { found["role"] = me.jobTitle }
            for link in me.urlAddresses.map({ String($0.value) }) {
                let key = MeCard.key(for: link)
                if found[key] == nil { found[key] = link }
            }
            for social in me.socialProfiles.map(\.value) {
                let service = social.service.lowercased()
                let handle = social.username.isEmpty ? social.urlString : social.username
                guard !handle.isEmpty else { continue }
                let key = service.contains("twitter") || service == "x" ? "x" : service.contains("linkedin") ? "linkedin"
                    : service.contains("github") ? "github" : service.contains("telegram") ? "telegram"
                    : service.contains("instagram") ? "instagram" : ""
                if !key.isEmpty, found[key] == nil { found[key] = handle }
            }
            if let home = me.postalAddresses.first?.value {
                let place = [home.city, home.country].filter { !$0.isEmpty }.joined(separator: ", ")
                if !place.isEmpty { found["location"] = place }
            }
            DispatchQueue.main.async { done(found.isEmpty ? nil : found) }
        }
    }

    /// Which profile key a link on your card is, by its site.
    static func key(for link: String) -> String {
        let host = (URL(string: link.contains("://") ? link : "https://" + link)?.host() ?? "").lowercased()
        if host.hasSuffix("linkedin.com") { return "linkedin" }
        if host == "x.com" || host.hasSuffix(".x.com") || host.hasSuffix("twitter.com") { return "x" }
        if host.hasSuffix("github.com") { return "github" }
        if host == "t.me" || host.hasSuffix("telegram.me") { return "telegram" }
        if host.hasSuffix("instagram.com") { return "instagram" }
        return "website"
    }

    /// Your card into the profile, where it has something and nobody has
    /// written that key yet. Quiet: no question, no word.
    @MainActor
    static func fillProfile(ask: Bool = false, _ done: ((Int) -> Void)? = nil) {
        let epoch = ContextPrivacy.shared.epoch
        profile(ask: ask) { found in
            guard ContextPrivacy.shared.current(epoch) else { done?(0); return }
            guard let found else { done?(0); return }
            var kept = Profile.load()
            let empty = found.filter { kept[$0.key].isEmpty && !kept.edited.contains($0.key) }
            let changed = kept.merge(empty, source: "contact card").changed
            if !changed.isEmpty { Profile.save(kept, origin: .manual(Set(changed))) }
            done?(changed.count)
        }
    }

    /// The numbers on your card, each with its label ("mobile"), only when
    /// Contacts said yes before: a phone box is never a reason to ask.
    /// Off the main thread; heard there too.
    nonisolated static func phones() -> [(number: String, label: String)] {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized,
              let me = try? CNContactStore().unifiedMeContactWithKeys(toFetch: [CNContactPhoneNumbersKey] as [CNKeyDescriptor])
        else { return [] }
        return me.phoneNumbers.map { labeled in
            (labeled.value.stringValue, labeled.label.map { CNLabeledValue<CNPhoneNumber>.localizedString(forLabel: $0) } ?? "")
        }
    }

    /// Whether Contacts has said yes before, so the page can offer your
    /// card without the question coming first.
    static var allowed: Bool { CNContactStore.authorizationStatus(for: .contacts) == .authorized }
}
