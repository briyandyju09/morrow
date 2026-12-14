import Foundation

/// Everything you can change in the You tab. Stored as settings.json; keys live in the Keychain, not here.
public struct Settings: Codable, Hashable {
    public var name: String = ""
    public var hosts: [CastMember] = [.juno, .ravi]
    public var guestVoices: [String] = ["onwK4e9ZLuTAKqWW03F9", "XrExE9yKIg1WjnnlVkGX", "TX3LPaxmHKxFdv7VOQHJ",
                                        "Xb7hH8MSUJpSbSDYk0k2", "pFZP5JQG7iQjIQuC4Bku", "nPczCjzI2devNBz1zQrb"]

    // The daily show
    public var dailySegments: [String] = DailySegment.allCases.map(\.rawValue)
    public var newsTopics: [String] = ["Tech, AI and Hack Club", "Dubai and the UAE", "World headlines", "Science and fun stuff"]
    public var studyWords: [String] = ["exam", "test", "quiz", "assignment", "homework", "tuition", "class", "revision",
                                       "physics", "chemistry", "maths", "biology", "english", "cbse", "boards"]
    public var lengthBias: Double = 0          // -1 shorter … +1 longer
    public var dailyTone: String = "Chaotic morning radio: high energy, silly bits, fake ads, running gags, dry and witty "
        + "humour, and the occasional roast. Fast, never mean, never padded."
    public var topicTone: String = "Smart and witty explainer. Juno and Ravi riff, but the listener should come away "
        + "actually understanding the topic. The guest brings real expertise and pushes back."

    // Sources
    public var slackChannels: [String] = []
    public var githubCIRepos: [String] = []
    public var intercomAdminID: String = ""
    public var gmailLabels: [String: String] = [:]   // Composio account id → your name for it ("hcb", "school")

    // Interests you always want considered
    public var interestList: [String] = []

    // Models and money
    public var cheapModel: String = "deepseek/deepseek-v4-flash"
    public var strongModel: String = "anthropic/claude-haiku-5.5"
    public var dailyCapUSD: Double = 1.0
    public var voiceEngine: String = "elevenlabs"     // one switch for the fallback, decided later

    // Where you are when the phone won't say
    public var homeLat: Double = 25.2048
    public var homeLon: Double = 55.2708
    public var homeLabel: String = "Dubai"

    // Playback
    public var rate: Float = 1.0

    public init() {}

    public func host(_ key: String) -> CastMember? { hosts.first { $0.key == key } }

    // Older settings files may miss newer fields: decode what's there, keep defaults for the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? def }
        name = v(.name, d.name); hosts = v(.hosts, d.hosts); guestVoices = v(.guestVoices, d.guestVoices)
        dailySegments = v(.dailySegments, d.dailySegments); newsTopics = v(.newsTopics, d.newsTopics)
        studyWords = v(.studyWords, d.studyWords); lengthBias = v(.lengthBias, d.lengthBias)
        dailyTone = v(.dailyTone, d.dailyTone); topicTone = v(.topicTone, d.topicTone)
        slackChannels = v(.slackChannels, d.slackChannels); githubCIRepos = v(.githubCIRepos, d.githubCIRepos)
        intercomAdminID = v(.intercomAdminID, d.intercomAdminID); gmailLabels = v(.gmailLabels, d.gmailLabels)
        interestList = v(.interestList, d.interestList); cheapModel = v(.cheapModel, d.cheapModel)
        strongModel = v(.strongModel, d.strongModel); dailyCapUSD = v(.dailyCapUSD, d.dailyCapUSD)
        voiceEngine = v(.voiceEngine, d.voiceEngine); homeLat = v(.homeLat, d.homeLat); homeLon = v(.homeLon, d.homeLon)
        homeLabel = v(.homeLabel, d.homeLabel); rate = v(.rate, d.rate)
    }
}

public enum DailySegment: String, CaseIterable, Codable {
    case yourDay = "your_day", needsYou = "needs_you", study, news, yourTopics = "your_topics"
    public var label: String {
        switch self {
        case .yourDay: return "Your day (calendar, reminders, weather)"
        case .needsYou: return "What needs you + waiting on"
        case .study: return "Study check-in"
        case .news: return "News"
        case .yourTopics: return "Your topics"
        }
    }
}

/// The keys you paste into the app. The app keeps them in the Keychain.
public enum SecretKey: String, CaseIterable, Codable {
    case hackClubAI = "HCAI_API_KEY", elevenLabs = "ELEVENLABS_API_KEY", composio = "COMPOSIO_API_KEY"
    case slack = "SLACK_USER_TOKEN", github = "GITHUB_TOKEN", intercom = "INTERCOM_TOKEN"
    public var label: String {
        switch self {
        case .hackClubAI: return "Hack Club AI"
        case .elevenLabs: return "ElevenLabs"
        case .composio: return "Composio (Gmail)"
        case .slack: return "Slack user token"
        case .github: return "GitHub token"
        case .intercom: return "Intercom token"
        }
    }
    public var hint: String {
        switch self {
        case .hackClubAI: return "ai.hackclub.com › Dashboard › Keys"
        case .elevenLabs: return "elevenlabs.io › Developers › API keys"
        case .composio: return "platform.composio.dev › API keys. Connect your 4 Gmails there first."
        case .slack: return "xoxp-… with channels:history, im:history, mpim:history, search:read, users:read"
        case .github: return "Fine-grained: notifications, read repos and actions"
        case .intercom: return "Intercom › Developer Hub › your app › Access token"
        }
    }
    public var required: Bool { self == .hackClubAI || self == .elevenLabs }
}

public protocol SecretStore: AnyObject {
    func get(_ key: SecretKey) -> String?
}

public final class MemorySecrets: SecretStore {
    public var values: [SecretKey: String]
    public init(_ values: [SecretKey: String] = [:]) { self.values = values }
    public func get(_ key: SecretKey) -> String? { values[key].flatMap { $0.isEmpty ? nil : $0 } }
}
