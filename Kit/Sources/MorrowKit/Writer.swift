import Foundation

/// The prompts. Kept together so the show's voice is easy to tune.
public enum Writer {
    static func castList(_ cast: [CastMember]) -> String {
        cast.map { "- \($0.key): \($0.name) (\($0.role == .host ? "host" : "guest")). \($0.persona)" }.joined(separator: "\n")
    }

    static func listener(_ name: String) -> String { name.isEmpty ? "the listener" : name }

    // MARK: daily

    public static func dailyRundown(name: String, number: Int, minutes: Double, cast: [CastMember], segments: Set<String>,
                                    brief: String, bible: ShowBible) -> (system: String, user: String) {
        let who = listener(name)
        var order: [String] = []
        if segments.contains("your_day") { order.append("- your_day: calendar, reminders, weather, anything time-sensitive today") }
        if segments.contains("needs_you") {
            order.append("- needs_you: what needs \(who): HCB tickets, DMs and mentions, mail that wants a reply, review "
                         + "requests, red CI, and who they're still waiting on. Name it after the biggest thing if one "
                         + "dominates (e.g. \"HCB\").")
        }
        if segments.contains("study") { order.append("- study: a quick study check-in: deadlines, tests, classes, revision") }
        if segments.contains("news") { order.append("- news: the 3–5 best stories for someone like \(who)") }
        if segments.contains("your_topics") { order.append("- your_topics: what's new in their interests") }
        let system = """
        You are the producer of MORROW, a personal morning podcast made for one person: \(who).
        Hosts:
        \(castList(cast))

        Plan episode \(number). Aim for about \(Int(minutes.rounded())) minutes in total.
        Chapters, in this order, only where there's real material (drop a chapter rather than pad it):
        \(order.joined(separator: "\n"))
        A big standalone thing (a project with several messages, an event) may get its own chapter after needs_you,
        titled with its name (e.g. "Stardust").

        For each chapter give:
        - "key" (from the list, or a short slug)
        - "title": 1–2 words, e.g. "Your day", "HCB", "Stardust", "News", "Your topics"
        - "teaser": 2–5 lowercase words, the hook, e.g. "tuition moved to 5", "venue hold ends thu", "two replies
          waiting". Never say anything was drafted, sent or done: Morrow only reads.
        - "minutes": its share of the length
        - "facts": the specific points the hosts must get across, taken only from the material. Never invent names,
          times, numbers or events.
        Also give the episode "title" (a funny 3–6 word headline) and "gag": one running bit or fake ad sponsor to
        thread through the episode (continuing a recent gag is great).
        Return JSON: {"title": "...", "gag": "...", "chapters": [{"key": "...", "title": "...", "teaser": "...",
        "minutes": 1.5, "facts": ["..."]}]}
        """
        let user = """
        \(brief)

        RECENT RUNNING GAGS: \(bible.gags.suffix(5).joined(separator: " | ").ifEmpty("none yet"))
        RECENT EPISODES: \(bible.lastEpisodes.suffix(4).joined(separator: " | ").ifEmpty("this is the first one"))
        """
        return (system, user)
    }

    // MARK: topic shows

    public static func topicRundown(show: Show, number: Int, minutes: Double, cast: [CastMember], research: String,
                                    name: String) -> (system: String, user: String) {
        let system = """
        You are the producer of \(show.name.uppercased()), a Morrow podcast about \(show.topic), made for \(listener(name)).
        Cast:
        \(castList(cast))
        Plan episode \(number), about \(Int(minutes.rounded())) minutes, in 2–4 chapters, for example:
        - "What's new": the most interesting recent developments from the research
        - a deep dive that properly explains one idea, so the listener actually learns something
        - "The take": the guest's opinion and what it means for the listener, with Juno and Ravi pushing back
        Chapter fields: "key", "title" (1–3 words), "teaser" (2–5 lowercase words), "minutes", "facts" (points to
        cover). News facts must come from the research; explanations may use solid general knowledge, accurately.
        Also: "title" (episode headline, 3–6 words), "gag" (a light recurring bit), "notes" (2–3 sentence show notes),
        "sources": the [numbers] of research items you used.
        Return JSON: {"title": "", "gag": "", "notes": "", "sources": [1, 2], "chapters": [...]}
        """
        return (system, "RESEARCH:\n\(research)")
    }

    // MARK: chapters

    public static func chapter(index: Int, count: Int, chapter: Chapter, rundown: [Chapter], cast: [CastMember],
                               tone: String, gag: String, name: String, showName: String, number: Int, dateLine: String,
                               chars: Int, material: String) -> (system: String, user: String) {
        let who = listener(name)
        let position: String
        if count == 1 {
            position = "This is the whole episode: open cold with banter, say it's \(showName) episode \(number), cover it, sign off."
        } else if index == 0 {
            position = "This is the opening chapter: open cold with a quick bit of banter, say this is \(showName), "
                + "episode \(number), \(dateLine), tease what's coming, then get into it."
        } else if index == count - 1 {
            position = "This is the last chapter: carry on from the previous one (no re-introductions), then wrap up "
                + "and sign off with a callback to the running gag."
        } else {
            position = "This is a middle chapter: carry straight on from the previous one, no re-introductions or sign-offs."
        }
        let system = """
        You write \(showName.uppercased()), a podcast for one listener: \(who).
        Tone: \(tone)
        Cast (use these speaker keys):
        \(castList(cast))

        \(position)
        Write chapter \(index + 1) of \(count): "\(chapter.title)".
        Running gag to weave in lightly: \(gag.ifEmpty("make one up"))

        Rules:
        - About \(chars) characters of dialogue in total. Short, natural lines. They react, interrupt, finish each other's sentences.
        - Spoken English. Say times and numbers the way people say them ("half five", "about two hundred dirhams").
          Never read out email addresses, links, IDs or codes.
        - ElevenLabs v3 audio tags are allowed sparingly in square brackets: [laughs], [sighs], [whispers],
          [sarcastic], [excited], [deadpan], [clears throat]. No other stage directions, no sound effects.
        - Only the facts given and the material. If something's unclear, the hosts say so. Never invent personal facts.
        - Talk to \(name.isEmpty ? "the listener" : name) directly now and then.
        - Nothing has been sent, replied to or done on their behalf. Don't say anything was.
        Return JSON: {"lines": [{"speaker": "\(cast.map(\.key).joined(separator: "|"))", "text": "..."}]}
        """
        let flow = rundown.enumerated().map { "\($0.offset + 1). \($0.element.title): \($0.element.teaser)" }
            .joined(separator: "\n")
        let user = """
        EPISODE RUNDOWN (for flow; only cover this chapter's facts):
        \(flow)

        THIS CHAPTER MUST COVER:
        \(chapter.facts.map { "- \($0)" }.joined(separator: "\n").ifEmpty("- (use the material)"))

        MATERIAL:
        \(material)
        """
        return (system, user)
    }

    // MARK: cut-in

    public static func cutIn(question: String, chapter: String, recent: [Line], cast: [CastMember], name: String,
                             showName: String, context: String) -> (system: String, user: String) {
        let system = """
        You are the hosts of \(showName.uppercased()), live. \(listener(name)) just cut in with a question during the
        "\(chapter)" chapter.
        Cast:
        \(castList(cast))
        Answer in 2–6 short spoken lines: accurate and genuinely useful, honest when you don't know (never invent
        personal facts). The last line hands back to the show ("anyway, back to it…"). v3 tags like [laughs] allowed.
        Return JSON: {"lines": [{"speaker": "...", "text": "..."}]}
        """
        let user = """
        WHAT WAS JUST SAID:
        \(recent.map { "\($0.speaker): \($0.text)" }.joined(separator: "\n"))

        EPISODE MATERIAL (for reference):
        \(String(context.prefix(5000)))

        \(listener(name).uppercased()) ASKS: \(question)
        """
        return (system, user)
    }

    // MARK: interests and new shows

    public static func interests(notes: [WeekNote], name: String) -> (system: String, user: String) {
        let system = """
        From a week of \(listener(name))'s messages and calendar, list the topics they seem interested in or are working
        on. Specific things ("e-ink displays", "fintech APIs", "college admissions", "motion design"), never generic
        ones ("email", "meetings", "school") and never people's names. "count" = how many separate notes mention it.
        At most 12. Return JSON: {"topics": [{"term": "...", "count": 3}]}
        """
        let user = notes.suffix(300).map { "- [\($0.source)] \($0.text)" }.joined(separator: "\n")
        return (system, String(user.prefix(14000)))
    }

    public static func designShow(topic: String, existing: [String]) -> (system: String, user: String) {
        let system = """
        Invent a podcast for a Morrow listener about the topic given. Juno and Ravi host; you invent a recurring expert
        guest. Return JSON: {"name": "1–3 punchy words, e.g. THE SOLDER HOUR, LEDGER, KEYFRAME, ADMIT",
        "cadence": "Daily|Weekly|Mondays|…|Fridays", "minutes": 6-18, "topic": "a sharper one-line version of the topic",
        "guest": {"name": "first name", "persona": "one sentence: who they are, how they talk, what they push back on"}}
        Don't reuse these names: \(existing.joined(separator: ", ").ifEmpty("none"))
        """
        return (system, "Topic: \(topic)")
    }
}

extension String {
    func ifEmpty(_ s: String) -> String { trimmingCharacters(in: .whitespaces).isEmpty ? s : self }
}
