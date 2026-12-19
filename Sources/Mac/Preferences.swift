import Foundation

/// The only persistent state. Fixed identifiers and booleans, never source
/// data, drafts, results, window names, or transcripts.
@MainActor
enum Preferences {
    #if TESTING
    static var pinned: [String] = []
    static var builtInsOnly = false
    static var systemTheme = false
    #else
    static var pinned: [String] {
        get { UserDefaults.standard.stringArray(forKey: "pinnedTools") ?? [] }
        set { UserDefaults.standard.set(newValue.filter { Catalog.item($0) != nil }.prefix(3).map { $0 }, forKey: "pinnedTools") }
    }
    static var builtInsOnly: Bool {
        get { UserDefaults.standard.bool(forKey: "builtInsOnly") }
        set { UserDefaults.standard.set(newValue, forKey: "builtInsOnly") }
    }
    static var systemTheme: Bool {
        get { UserDefaults.standard.bool(forKey: "followSystem") }
        set { UserDefaults.standard.set(newValue, forKey: "followSystem") }
    }
    #endif
}
