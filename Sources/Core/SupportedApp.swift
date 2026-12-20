import Foundation

/// The recognizer can select one of these identities. It can never supply
/// a path, bundle identifier, signing requirement or launch arguments.
enum SupportedApp: String, CaseIterable, Sendable {
    case calculator = "Calculator"
    case calendar = "Calendar"
    case clock = "Clock"
    case dictionary = "Dictionary"
    case finder = "Finder"
    case freeform = "Freeform"
    case maps = "Maps"
    case music = "Music"
    case notes = "Notes"
    case preview = "Preview"
    case reminders = "Reminders"
    case safari = "Safari"
    case settings = "System Settings"
    case textEdit = "TextEdit"
    case weather = "Weather"
    case mail = "Mail"
    case messages = "Messages"
    case contacts = "Contacts"
    case faceTime = "FaceTime"
    case photos = "Photos"
    case books = "Books"
    case podcasts = "Podcasts"
    case tv = "TV"
    case stickies = "Stickies"
    case stocks = "Stocks"
    case quickTime = "QuickTime Player"
    case voiceMemos = "Voice Memos"
    case chess = "Chess"
    case news = "News"
    case activityMonitor = "Activity Monitor"
    case chrome = "Google Chrome"
    case spotify = "Spotify"
    case word = "Microsoft Word"
    case excel = "Microsoft Excel"
    case powerPoint = "Microsoft PowerPoint"
    case teams = "Microsoft Teams"
    case whatsApp = "WhatsApp"
    case telegram = "Telegram"
    case keynote = "Keynote"
    case pages = "Pages"
    case numbers = "Numbers"
    case claude = "Claude"
    case pyCharm = "PyCharm"
    case vsCode = "Visual Studio Code"
    case dbeaver = "DBeaver"
    case oneDrive = "OneDrive"

    private var identity: (identifier: String, team: String?) {
        switch self {
        case .calculator: ("com.apple.calculator", nil)
        case .calendar: ("com.apple.iCal", nil)
        case .clock: ("com.apple.clock", nil)
        case .dictionary: ("com.apple.Dictionary", nil)
        case .finder: ("com.apple.finder", nil)
        case .freeform: ("com.apple.freeform", nil)
        case .maps: ("com.apple.Maps", nil)
        case .music: ("com.apple.Music", nil)
        case .notes: ("com.apple.Notes", nil)
        case .preview: ("com.apple.Preview", nil)
        case .reminders: ("com.apple.reminders", nil)
        case .safari: ("com.apple.Safari", nil)
        case .settings: ("com.apple.systempreferences", nil)
        case .textEdit: ("com.apple.TextEdit", nil)
        case .weather: ("com.apple.weather", nil)
        case .mail: ("com.apple.mail", nil)
        case .messages: ("com.apple.MobileSMS", nil)
        case .contacts: ("com.apple.AddressBook", nil)
        case .faceTime: ("com.apple.FaceTime", nil)
        case .photos: ("com.apple.Photos", nil)
        case .books: ("com.apple.iBooksX", nil)
        case .podcasts: ("com.apple.podcasts", nil)
        case .tv: ("com.apple.TV", nil)
        case .stickies: ("com.apple.Stickies", nil)
        case .stocks: ("com.apple.stocks", nil)
        case .quickTime: ("com.apple.QuickTimePlayerX", nil)
        case .voiceMemos: ("com.apple.VoiceMemos", nil)
        case .chess: ("com.apple.Chess", nil)
        case .news: ("com.apple.news", nil)
        case .activityMonitor: ("com.apple.ActivityMonitor", nil)
        case .chrome: ("com.google.Chrome", "EQHXZ8M8AV")
        case .spotify: ("com.spotify.client", "2FNC3A47ZF")
        case .word: ("com.microsoft.Word", "UBF8T346G9")
        case .excel: ("com.microsoft.Excel", "UBF8T346G9")
        case .powerPoint: ("com.microsoft.Powerpoint", "UBF8T346G9")
        case .teams: ("com.microsoft.teams2", "UBF8T346G9")
        case .whatsApp: ("net.whatsapp.WhatsApp", "57T9237FN3")
        case .telegram: ("ru.keepcoder.Telegram", "6N38VWS5BX")
        case .keynote: ("com.apple.iWork.Keynote", "74J34U3R6X")
        case .pages: ("com.apple.iWork.Pages", "74J34U3R6X")
        case .numbers: ("com.apple.iWork.Numbers", "74J34U3R6X")
        case .claude: ("com.anthropic.claudefordesktop", "Q6L2SF6YDW")
        case .pyCharm: ("com.jetbrains.pycharm", "2ZEFAR8TH3")
        case .vsCode: ("com.microsoft.VSCode", "UBF8T346G9")
        case .dbeaver: ("org.jkiss.dbeaver.core.product", "42B6MDKMW8")
        case .oneDrive: ("com.microsoft.OneDrive", "UBF8T346G9")
        }
    }

    var identifier: String { identity.identifier }
    var team: String? { identity.team }

    // Resolve the common duplicate name once so review and launch agree.
    private static let codePath: String = {
        let standard = "/Applications/Visual Studio Code.app"
        let duplicate = "/Applications/Visual Studio Code 2.app"
        return !FileManager.default.fileExists(atPath: standard) && FileManager.default.fileExists(atPath: duplicate)
            ? duplicate : standard
    }()

    var path: String {
        switch self {
        case .finder: "/System/Library/CoreServices/Finder.app"
        case .safari: "/System/Cryptexes/App/System/Applications/Safari.app"
        case .activityMonitor: "/System/Applications/Utilities/Activity Monitor.app"
        case .voiceMemos: "/System/Applications/VoiceMemos.app"
        #if IGRIS_CONTROL
        case .pyCharm:
            FileManager.default.fileExists(atPath: InstalledApp.personal.appendingPathComponent("PyCharm.app").path)
                ? InstalledApp.personal.appendingPathComponent("PyCharm.app").path : "/Applications/PyCharm.app"
        #endif
        case .vsCode: Self.codePath
        default: (team == nil ? "/System/Applications/" : "/Applications/") + rawValue + ".app"
        }
    }

    static func matching(_ name: String) -> Self? {
        switch name.lowercased() {
        case "settings", "system preferences": .settings
        case "text edit": .textEdit
        case "free form": .freeform
        case "facetime", "face time": .faceTime
        case "apple music": .music
        case "apple maps": .maps
        case "apple tv": .tv
        case "apple notes": .notes
        case "apple mail": .mail
        case "imessage", "i message", "i messages": .messages
        case "quicktime", "quick time", "quick time player": .quickTime
        case "chrome", "chrome browser", "google chrome browser", "my chrome browser": .chrome
        case "word": .word
        case "excel": .excel
        case "powerpoint", "power point", "microsoft power point": .powerPoint
        case "teams": .teams
        case "whats app", "what's app", "what’s app": .whatsApp
        case "vs code", "vscode", "v s code": .vsCode
        case "pie charm", "py charm": .pyCharm
        case "d beaver": .dbeaver
        case "one drive": .oneDrive
        default: allCases.first { $0.rawValue.lowercased() == name.lowercased() }
        }
    }
}
