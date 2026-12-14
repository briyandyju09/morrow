import AVFoundation
import MorrowKit
import SwiftUI

struct YouView: View {
    @EnvironmentObject var model: AppModel
    @State private var keys = false
    @State private var voicePicker: String?       // host key being edited
    @State private var newInterest = ""
    @State private var newTopic = ""
    @State private var confirmClear = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 26) {
                ScreenTitle(text: "YOU").padding(.top, 12)

                Section2(title: "You") {
                    row("Your name") {
                        TextField("What the hosts call you", text: $model.settings.name)
                            .font(.ui(15, .medium)).multilineTextAlignment(.trailing)
                    }
                    Divider2()
                    row("Weather for") {
                        Text(model.settings.homeLabel + " (or where you are)").font(.ui(14, .regular)).foregroundColor(Palette.grey)
                    }
                }

                keysSection
                budgetSection
                hostsSection
                dailySection
                interestsSection
                sourcesSection
                storageSection

                Text("Morrow only reads. It never sends, replies or changes anything in your accounts.")
                    .font(.ui(12, .regular)).foregroundColor(Palette.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .sheet(isPresented: $keys) { KeysView().environmentObject(model) }
        .sheet(item: Binding(get: { voicePicker.map { IDBox(id: $0) } }, set: { voicePicker = $0?.id })) { box in
            VoicePicker(hostKey: box.id).environmentObject(model)
        }
        .task { await model.refreshVoiceInfo() }
    }

    func row<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack {
            Text(title).font(.ui(15)).foregroundColor(Palette.ink)
            Spacer(minLength: 12)
            content()
        }
        .padding(.vertical, 12)
    }

    // MARK: Keys

    var keysSection: some View {
        Section2(title: "Keys") {
            Button { keys = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.hasKeys ? "Hack Club AI and ElevenLabs are set" : "Add your keys to start")
                            .font(.ui(15)).foregroundColor(Palette.ink)
                        Text(connectedLine).font(.ui(13, .regular)).foregroundColor(Palette.grey)
                    }
                    Spacer()
                    Image(systemName: model.hasKeys ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundColor(model.hasKeys ? Palette.green : Palette.red)
                    Image(systemName: "chevron.right").font(.system(size: 13)).foregroundColor(Palette.faint)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(model.keysChanged)
        }
    }

    var connectedLine: String {
        let optional: [SecretKey] = [.composio, .slack, .github, .intercom]
        let on = optional.filter { model.hasKey($0) }.map(\.label)
        return on.isEmpty ? "No sources connected yet" : "Reading from " + on.joined(separator: ", ")
    }

    // MARK: Budget

    var budgetSection: some View {
        Section2(title: "Today's budget") {
            let spent = model.budget.spentToday()
            let cap = model.settings.dailyCapUSD
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "$%.2f", spent)).font(.display(30)).foregroundColor(Palette.ink)
                    Text(String(format: "of $%.2f Hack Club AI", cap)).font(.ui(14, .medium)).foregroundColor(Palette.grey)
                    Spacer()
                }
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(Purpose.allCases, id: \.self) { p in
                            Rectangle().fill(color(p))
                                .frame(width: max(0, g.size.width * min(1, model.budget.spentToday(p) / max(cap, 0.01))))
                        }
                        Spacer(minLength: 0)
                    }
                    .background(Palette.rule)
                    .clipShape(Capsule())
                }
                .frame(height: 8)
                HStack(spacing: 12) {
                    ForEach(Purpose.allCases, id: \.self) { p in
                        HStack(spacing: 4) {
                            Circle().fill(color(p)).frame(width: 7, height: 7)
                            Text(p.label).font(.ui(11, .regular)).foregroundColor(Palette.grey)
                        }
                    }
                }
                Text("Resets at midnight UTC. Past 70% the hosts get cheaper and shorter.")
                    .font(.ui(12, .regular)).foregroundColor(Palette.faint)
            }
            .padding(.vertical, 12)
            Divider2()
            HStack {
                Text("ElevenLabs").font(.ui(15)).foregroundColor(Palette.ink)
                Spacer()
                if let c = model.credits {
                    Text("\(c.used.formatted()) / \(c.limit.formatted()) characters").font(.ui(14, .regular)).foregroundColor(Palette.grey)
                } else {
                    Text(model.hasKey(.elevenLabs) ? "…" : "not set").font(.ui(14, .regular)).foregroundColor(Palette.faint)
                }
            }
            .padding(.vertical, 12)
            if let r = model.credits?.resets {
                Text("Resets \(r.formatted(date: .abbreviated, time: .omitted))").font(.ui(12, .regular)).foregroundColor(Palette.faint)
                    .padding(.bottom, 10)
            }
        }
    }

    func color(_ p: Purpose) -> Color {
        switch p {
        case .daily: return Palette.red
        case .topics: return Palette.blue
        case .cutin: return Palette.green
        case .interests: return Palette.pink
        }
    }

    // MARK: Hosts

    var hostsSection: some View {
        Section2(title: "Hosts") {
            ForEach(Array(model.settings.hosts.enumerated()), id: \.element.key) { i, h in
                if i > 0 { Divider2() }
                Button { voicePicker = h.key } label: {
                    HStack(spacing: 12) {
                        Circle().fill(Color(hex: h.colorHex)).frame(width: 34, height: 34)
                            .overlay(Text(String(h.name.prefix(1))).font(.ui(15)).foregroundColor(Palette.paper))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.name).font(.ui(15)).foregroundColor(Palette.ink)
                            Text(voiceName(h.voiceID)).font(.ui(13, .regular)).foregroundColor(Palette.grey)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13)).foregroundColor(Palette.faint)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider2()
            row("Playback speed") {
                Picker("", selection: $model.settings.rate) {
                    ForEach([Float(0.8), 1, 1.2, 1.5, 1.8], id: \.self) { Text(String(format: "%g×", $0)).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
    }

    func voiceName(_ id: String) -> String {
        model.voices.first { $0.id == id }?.name ?? (id == CastMember.juno.voiceID ? "Jessica" : id == CastMember.ravi.voiceID ? "Eric" : "Custom voice")
    }

    // MARK: Daily show

    var dailySection: some View {
        Section2(title: "Your morning show") {
            ForEach(DailySegment.allCases, id: \.self) { seg in
                Toggle(isOn: Binding(
                    get: { model.settings.dailySegments.contains(seg.rawValue) },
                    set: { on in
                        var s = model.settings.dailySegments.filter { $0 != seg.rawValue }
                        if on { s.append(seg.rawValue) }
                        // keep the canonical order
                        model.settings.dailySegments = DailySegment.allCases.map(\.rawValue).filter { s.contains($0) }
                    })) {
                    Text(seg.label).font(.ui(15)).foregroundColor(Palette.ink)
                }
                .tint(Palette.red)
                .padding(.vertical, 6)
            }
            Divider2()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Length").font(.ui(15)).foregroundColor(Palette.ink)
                    Spacer()
                    Text(model.settings.lengthBias < -0.3 ? "Shorter" : model.settings.lengthBias > 0.3 ? "Longer" : "Fits the day")
                        .font(.ui(14, .regular)).foregroundColor(Palette.grey)
                }
                Slider(value: $model.settings.lengthBias, in: -1...1, step: 0.25).tint(Palette.ink)
            }
            .padding(.vertical, 10)
            Divider2()
            VStack(alignment: .leading, spacing: 8) {
                Text("News topics").font(.ui(15)).foregroundColor(Palette.ink)
                ForEach(model.settings.newsTopics, id: \.self) { t in
                    HStack {
                        Text(t).font(.ui(14, .regular)).foregroundColor(Palette.ink)
                        Spacer()
                        Button { model.settings.newsTopics.removeAll { $0 == t } } label: {
                            Image(systemName: "minus.circle").foregroundColor(Palette.faint)
                        }
                    }
                }
                HStack {
                    TextField("Add a news topic", text: $newTopic).font(.ui(14, .regular)).onSubmit(addTopic)
                    Button(action: addTopic) { Image(systemName: "plus.circle.fill").foregroundColor(Palette.ink) }
                }
            }
            .padding(.vertical, 10)
            Group {
                Divider2()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Daily show style").font(.ui(15)).foregroundColor(Palette.ink)
                    TextEditorBox(text: $model.settings.dailyTone)
                }
                .padding(.vertical, 10)
                Divider2()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Topic show style").font(.ui(15)).foregroundColor(Palette.ink)
                    TextEditorBox(text: $model.settings.topicTone)
                }
                .padding(.vertical, 10)
                Divider2()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Study words").font(.ui(15)).foregroundColor(Palette.ink)
                    Text("Calendar events and reminders with these words go in the study check-in.")
                        .font(.ui(12, .regular)).foregroundColor(Palette.faint)
                    TextField("exam, test, tuition…", text: Binding(
                        get: { model.settings.studyWords.joined(separator: ", ") },
                        set: { model.settings.studyWords = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
                        .font(.ui(14, .regular))
                }
                .padding(.vertical, 10)
            }
        }
    }

    func addTopic() {
        let t = newTopic.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !model.settings.newsTopics.contains(t) else { return }
        model.settings.newsTopics.append(t)
        newTopic = ""
    }

    // MARK: Interests

    var interestsSection: some View {
        Section2(title: "What you're into") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your list").font(.ui(15)).foregroundColor(Palette.ink)
                Text("Always counts for your topics segment and show ideas.").font(.ui(12, .regular)).foregroundColor(Palette.faint)
                FlowLayout(model.settings.interestList) { t in
                    Button { model.setInterestList(model.settings.interestList.filter { $0 != t }) } label: {
                        HStack(spacing: 4) {
                            Text(t).font(.ui(14, .medium))
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        }
                        .foregroundColor(Palette.paper)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Palette.ink))
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    TextField("Add something you're into", text: $newInterest).font(.ui(14, .regular)).onSubmit(addInterest)
                    Button(action: addInterest) { Image(systemName: "plus.circle.fill").foregroundColor(Palette.ink) }
                }
            }
            .padding(.vertical, 10)
            let learned = model.interests.filter { !$0.pinned && !$0.dismissed && $0.score > 0.5 }.sorted { $0.score > $1.score }.prefix(10)
            if !learned.isEmpty {
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Picked up from your week").font(.ui(15)).foregroundColor(Palette.ink)
                    FlowLayout(learned.map(\.term)) { t in
                        Menu {
                            Button { model.setInterestList(model.settings.interestList + [t]) } label: { Label("Add to my list", systemImage: "plus") }
                            Button(role: .destructive) {
                                if let i = model.interests.first(where: { $0.term == t }) { model.dismissSuggestion(i) }
                            } label: { Label("Not interested", systemImage: "hand.thumbsdown") }
                        } label: {
                            Text(t).font(.ui(14, .medium)).foregroundColor(Palette.ink)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().stroke(Palette.rule, lineWidth: 1.5))
                        }
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }

    func addInterest() {
        let t = newInterest.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !model.settings.interestList.contains(where: { $0.lowercased() == t.lowercased() }) else { return }
        model.setInterestList(model.settings.interestList + [t])
        newInterest = ""
    }

    // MARK: Sources

    var sourcesSection: some View {
        Section2(title: "Sources") {
            listField("Slack channels to watch", "#hcb, #stardust", $model.settings.slackChannels)
            Divider2()
            listField("GitHub repos for CI", "owner/repo", $model.settings.githubCIRepos)
            Divider2()
            VStack(alignment: .leading, spacing: 4) {
                Text("Intercom admin ID").font(.ui(15)).foregroundColor(Palette.ink)
                TextField("Optional: only your assigned tickets", text: $model.settings.intercomAdminID)
                    .font(.ui(14, .regular)).keyboardType(.numberPad)
            }
            .padding(.vertical, 10)
            Divider2()
            VStack(alignment: .leading, spacing: 4) {
                Text("Models").font(.ui(15)).foregroundColor(Palette.ink)
                TextField("Cheap model", text: $model.settings.cheapModel).font(.ui(13, .regular)).disableAutocorrection(true).textInputAutocapitalization(.never)
                TextField("Strong model", text: $model.settings.strongModel).font(.ui(13, .regular)).disableAutocorrection(true).textInputAutocapitalization(.never)
            }
            .padding(.vertical, 10)
        }
    }

    func listField(_ title: String, _ placeholder: String, _ list: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.ui(15)).foregroundColor(Palette.ink)
            TextField(placeholder, text: Binding(
                get: { list.wrappedValue.joined(separator: ", ") },
                set: { list.wrappedValue = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
                .font(.ui(14, .regular)).disableAutocorrection(true).textInputAutocapitalization(.never)
        }
        .padding(.vertical, 10)
    }

    // MARK: Storage

    var storageSection: some View {
        Section2(title: "Storage") {
            row("On this phone") {
                Text(ByteCountFormatter.string(fromByteCount: model.store.bytesUsed(), countStyle: .file))
                    .font(.ui(14, .regular)).foregroundColor(Palette.grey)
            }
            Divider2()
            Button { confirmClear = true } label: {
                Text("Delete episodes older than a week").font(.ui(15)).foregroundColor(Palette.red).padding(.vertical, 12)
            }
            .buttonStyle(.plain)
        }
        .alert("Delete old episodes?", isPresented: $confirmClear) {
            Button("Delete", role: .destructive) { model.clearOldEpisodes() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Episodes and their audio from more than 7 days ago. Podcast downloads stay.") }
    }
}

struct IDBox: Identifiable { var id: String }

struct TextEditorBox: View {
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text)
            .font(.ui(14, .regular))
            .frame(height: 84)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10).stroke(Palette.rule, lineWidth: 1.5))
    }
}

// MARK: - Keys

struct KeysView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var drafts: [SecretKey: String] = [:]
    @State private var saved: Set<SecretKey> = []

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("KEYS").font(.display(34)).foregroundColor(Palette.ink)
                    Spacer()
                    Button("Done") { dismiss() }.font(.ui(15)).foregroundColor(Palette.ink)
                }
                .padding(.top, 20)
                Text("Stored in this iPhone's Keychain, never shown again after you save. Only the first two are needed.")
                    .font(.ui(14, .regular)).foregroundColor(Palette.grey).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(SecretKey.allCases, id: \.self) { k in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(k.label).font(.ui(16)).foregroundColor(Palette.ink)
                            if k.required { Text("NEEDED").label(Palette.red, size: 10) }
                            Spacer()
                            if model.hasKey(k) {
                                Label(saved.contains(k) ? "Saved" : "Set", systemImage: "checkmark.circle.fill")
                                    .font(.ui(13)).foregroundColor(Palette.green)
                            }
                        }
                        Text(k.hint).font(.ui(12, .regular)).foregroundColor(Palette.faint).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            SecureField(model.hasKey(k) ? "Paste to replace" : "Paste key", text: Binding(
                                get: { drafts[k] ?? "" }, set: { drafts[k] = $0 }))
                                .font(.ui(14, .regular))
                                .textInputAutocapitalization(.never).disableAutocorrection(true)
                            if !(drafts[k] ?? "").isEmpty {
                                Button("Save") {
                                    model.setKey(k, drafts[k] ?? "")
                                    drafts[k] = nil
                                    saved.insert(k)
                                    Haptic.tap()
                                }
                                .font(.ui(14)).foregroundColor(Palette.ink)
                            } else if model.hasKey(k) {
                                Button("Remove") { model.setKey(k, ""); saved.remove(k) }
                                    .font(.ui(13)).foregroundColor(Palette.red)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.6)))
                    }
                    .padding(.top, 22)
                }

                Text("Gmail goes through Composio: connect your Gmail accounts on composio.dev first, then paste its API key here. Morrow lists the connected accounts by itself.")
                    .font(.ui(12, .regular)).foregroundColor(Palette.faint).padding(.top, 24)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .background(Palette.paper.ignoresSafeArea())
    }
}

// MARK: - Voices

struct VoicePicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var hostKey: String
    @State private var name = ""
    @State private var preview: AVPreview?

    var host: CastMember? { model.settings.host(hostKey) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("VOICE").font(.display(34)).foregroundColor(Palette.ink)
                Spacer()
                Button("Done") { save(); dismiss() }.font(.ui(15)).foregroundColor(Palette.ink)
            }
            .padding(.top, 20)
            TextField("Host name", text: $name).font(.ui(20)).padding(.vertical, 12)
            Divider2(color: Palette.ink)
            if model.voices.isEmpty {
                Text(model.hasKey(.elevenLabs) ? "Loading your ElevenLabs voices…" : "Add your ElevenLabs key to pick voices.")
                    .font(.ui(14, .regular)).foregroundColor(Palette.grey).padding(.top, 16)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.voices) { v in
                            HStack(spacing: 12) {
                                Image(systemName: host?.voiceID == v.id ? "largecircle.fill.circle" : "circle")
                                    .foregroundColor(host?.voiceID == v.id ? Palette.red : Palette.faint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(v.name).font(.ui(15)).foregroundColor(Palette.ink)
                                    if !v.description.isEmpty {
                                        Text(v.description).font(.ui(12, .regular)).foregroundColor(Palette.grey).lineLimit(2)
                                    }
                                }
                                Spacer()
                                if let p = v.previewURL, let u = URL(string: p) {
                                    Button { preview = AVPreview(url: u) } label: {
                                        Image(systemName: "speaker.wave.2").foregroundColor(Palette.ink)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                            .onTapGesture { pick(v.id) }
                            Divider2()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { name = host?.name ?? "" }
        .task { await model.refreshVoiceInfo() }
    }

    func pick(_ id: String) {
        guard let i = model.settings.hosts.firstIndex(where: { $0.key == hostKey }) else { return }
        model.settings.hosts[i].voiceID = id
        Haptic.tap()
    }

    func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, let i = model.settings.hosts.firstIndex(where: { $0.key == hostKey }) else { return }
        model.settings.hosts[i].name = n
    }
}

/// Plays a voice's short preview clip.
final class AVPreview {
    private static var player: AVPlayer?
    init(url: URL) {
        AVPreview.player = AVPlayer(url: url)
        AVPreview.player?.play()
    }
}
