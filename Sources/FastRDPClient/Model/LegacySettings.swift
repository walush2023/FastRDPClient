import Foundation

/// Settings from before the bundle ID became com.walush.fastrdpclient (MacRDP used com.walush.macrdp,
/// and io.github.macrdp before that). Copied over once, before anything reads UserDefaults.
enum LegacySettings {
    private static let doneKey = "migratedLegacySettings"
    private static let legacyDomains = ["com.walush.macrdp", "io.github.macrdp"]

    static func migrateOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        for domain in legacyDomains {
            guard let old = defaults.persistentDomain(forName: domain) else { continue }
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: doneKey)
    }
}
