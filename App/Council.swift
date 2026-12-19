import SwiftUI

struct CouncilInvite: Equatable {
    var cavalry = false
    var models: [String] = []
    var bots: [String] = []
    var active: Bool { cavalry || !bots.isEmpty }
    var body: [String: Any] { ["cavalry": cavalry, "models": cavalry ? models : [], "bots": bots] }

    var teamName: String {
        let names = models.isEmpty ? "Auto" : models.map { CodeTeam.short($0) }.joined(separator: " + ")
        switch bots.count {
        case 0: return names
        case 1: return names + " · 1 bot"
        default: return names + " · \(bots.count) bottar"
        }
    }

    mutating func setOrkan(_ enabled: Bool) {
        cavalry = enabled
        if !enabled { models.removeAll() }
    }

    mutating func toggle(_ id: String, bot: Bool) {
        var list = bot ? bots : models
        if list.contains(id) { list.removeAll { $0 == id } }
        else if list.count < 2 { list.append(id) }
        if bot { bots = list } else { models = list }
    }
}

struct CouncilMeeting: Decodable, Equatable {
    struct Member: Decodable, Equatable {
        let name, model, task, status: String
        let bot: String?
        let report: String?
        var active: Bool { !["Väntar", "Klar", "Kunde inte delta"].contains(status) }
    }
    let members: [Member]
    let step: String
    var current: String { members.first(where: \.active)?.status ?? step }
}

struct BeachMeeting: Identifiable {
    let id: String
    let bots: [String]
    let meeting: CouncilMeeting
}

struct InviteSheet: View {
    let chat: ChatModel
    let draft: ChatDraft
    @State var choice: CouncilInvite
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still

    private var guests: [BotProfile] { chat.companions.filter { $0.id != chat.open } }

    private func apply() {
        guard draft === chat.draft, draft.photos.isEmpty, !draft.importing else { dismiss(); return }
        let available = Set(guests.map(\.id))
        choice.bots.removeAll { !available.contains($0) }
        if choice.cavalry && !draft.invite.cavalry { Haptics.orkanBurst() }
        draft.invite = choice
        dismiss()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44).frost(Circle(), white: 0.62)
                }
                .accessibilityLabel("Avbryt")
                Spacer()
                Text("Samarbeta").font(.system(.title2, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Klar", action: apply)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 60, minHeight: 40)
                    .background(Color.ink, in: Capsule())
            }
            .padding(.top, 20)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: Binding(get: { choice.cavalry }, set: { choice.setOrkan($0) })) {
                            HStack(spacing: 9) {
                                CycloneSign()
                                    .stroke(style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                                    .frame(width: 27, height: 27)
                                Text("Orkan").font(.system(.title2, design: .serif))
                            }
                        }
                        .tint(Color.ink)
                        .accessibilityLabel("Orkan")
                        Text("Flera modeller samarbetar om nästa fråga. Din chatt leder.")
                            .font(.subheadline).foregroundStyle(Color.ink.opacity(0.75))
                    }

                    if choice.cavalry {
                        models
                        Text("Modellerna kan söka på webben och får upp till sex tidigare meddelanden härifrån. Det går åt mer kvot.")
                            .font(.footnote).foregroundStyle(Color.ink.opacity(0.72))
                    }
                    if !guests.isEmpty { bots }
                }
                .padding(.bottom, 30)
                .animation(still ? nil : .smooth(duration: 0.26), value: choice.cavalry)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 22)
        .buttonStyle(.plain)
        .foregroundStyle(Color.ink)
        .background(.white.opacity(0.46))
        .environment(\.colorScheme, .light)
        .presentationBackground(.regularMaterial)
        .presentationDragIndicator(.visible)
        .presentationDetents([.fraction(0.78), .large])
        .onChange(of: chat.visit) { dismiss() }
        .sensoryFeedback(.selection, trigger: choice)
    }

    private var models: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Medhjälpare").font(.headline)
                Spacer()
                Button { choice.models.removeAll() } label: {
                    HStack(spacing: 6) {
                        if choice.models.isEmpty { Image(systemName: "checkmark") }
                        Text("Auto")
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 15).frame(height: 36)
                    .foregroundStyle(choice.models.isEmpty ? Color.white : Color.ink)
                    .background(choice.models.isEmpty ? Color.ink : Color.white.opacity(0.73), in: Capsule())
                    .frame(minHeight: 44)
                }
                .accessibilityAddTraits(choice.models.isEmpty ? .isSelected : [])
            }
            ForEach([Brain.claude, .gpt, .gemini]) { company in
                VStack(alignment: .leading, spacing: 5) {
                    Text(company.name).font(.footnote.weight(.medium))
                    HStack(spacing: 6) {
                        ForEach(company.models) { model in
                            let selected = choice.models.contains(model.id)
                            let locked = choice.models.count == 2 && !selected
                            Button { choice.toggle(model.id, bot: false) } label: {
                                Text(model.name).font(.subheadline.weight(.medium))
                                    .lineLimit(1).minimumScaleFactor(0.70)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .foregroundStyle(selected ? .white : Color.ink)
                                    .background(selected ? Color.ink : Color.white.opacity(0.81), in: Capsule())
                                    .frame(minHeight: 44)
                                    .contentShape(.rect)
                            }
                            .disabled(locked).opacity(locked ? 0.46 : 1)
                            .accessibilityLabel(Brain.displayName(model.id))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }
            Text(choice.models.isEmpty ? "Butlern väljer åt dig. Du kan själv välja upp till två." : "\(choice.models.count) av 2 valda")
                .font(.footnote).foregroundStyle(Color.ink.opacity(0.72))
        }
    }

    private var bots: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bjud in bottar").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
                ForEach(guests) { bot in
                    let selected = choice.bots.contains(bot.id)
                    let locked = choice.bots.count == 2 && !selected
                    Button { choice.toggle(bot.id, bot: true) } label: {
                        HStack(spacing: 7) {
                            BotFigureView(shape: bot.botShape, expression: selected ? .happy : .idle, size: 31)
                            Text(bot.name).font(.subheadline.weight(.medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                        }
                        .frame(height: 46).padding(.leading, 7).padding(.trailing, 12)
                        .foregroundStyle(selected ? Color.white : Color.ink)
                        .background(selected ? Color.ink : Color.white.opacity(0.74), in: Capsule())
                        .contentShape(.capsule)
                    }
                    .disabled(locked).opacity(locked ? 0.47 : 1)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text("Upp till två bottar får din nya fråga. Deras privata chattar stannar hos dem.")
                .font(.footnote).foregroundStyle(Color.ink.opacity(0.72))
        }
    }
}

struct MeetingSheet: View {
    let chat: ChatModel
    let id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Samarbete").font(.system(.title2, design: .serif))
                    Spacer()
                    Button("Klar") { dismiss() }.buttonStyle(CardButton())
                }
                if let meeting = chat.meetings[id] {
                    ForEach(Array(meeting.members.enumerated()), id: \.offset) { _, member in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(member.name).font(.headline)
                            Text(member.task + " · " + member.status).font(.subheadline)
                            if let report = member.report { Text(report).font(.system(.body, design: .serif)) }
                            if member.bot != nil { Text(Brain.displayName(member.model)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    Button("Stoppa samarbetet", role: .destructive) { chat.stopCouncil(id) }
                } else { Text("Samarbetet är avslutat.") }
            }.padding(26)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.thinMaterial)
        .presentationDragIndicator(.visible)
    }
}

/// Samma lilla stjärnbild i chatten och bakom Kod. Ljuset når ledaren vid överlämningen.
struct CouncilStars: View {
    let count: Int
    let handoff: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var changed = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: still)) { timeline in
            Canvas { ctx, size in
                let t = still ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                let elapsed = timeline.date.timeIntervalSince(changed)
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.44)
                func star(_ point: CGPoint, _ color: Color, _ radius: CGFloat) {
                    let r = radius * 6
                    let rect = CGRect(x: point.x-r, y: point.y-r, width: r*2, height: r*2)
                    ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [.white, color.opacity(0.52), .clear]),
                              center: point, startRadius: radius * 0.45, endRadius: r))
                }
                for i in 1..<max(1, count) {
                    let angle = Double(i-1) * 2 * .pi / Double(max(2, count-1)) + sin(t * 0.29) * 0.32
                    let x = cos(angle) * size.width * 0.36
                    let y = sin(angle + t * 0.23) * size.height * 0.27
                    let color: Color = i.isMultiple(of: 2) ? .cyan : .orange
                    let power = handoff && elapsed > 2 ? 0.75 : 1.65 + sin(t * 2 + angle) * 0.28
                    star(CGPoint(x: center.x + x, y: center.y + y), color, power)
                    let progress = (elapsed - Double(i-1) * 0.25) / 1.6
                    if handoff && !still && progress > 0 && progress < 1 {
                        for j in 0..<10 {
                            let s = max(0, progress - Double(j) / 48)
                            let point = CGPoint(x: center.x + x*(1-s), y: center.y + y*(1-s) - sin(s * .pi)*size.height*0.12)
                            star(point, color, 1.4 - Double(j) * 0.12)
                        }
                    }
                }
                star(center, .white, handoff ? 2.4 : 1.9)
            }
        }
        .onChange(of: handoff) { changed = .now }
        .accessibilityHidden(true)
    }
}

struct CollaborationChoice: View {
    let chat: ChatModel
    let draft: ChatDraft
    var hideOrkan: Bool = false
    let edit: () -> Void

    private var mention: String? {
        guard draft.photos.isEmpty, !draft.importing, draft.invite.bots.count < 2,
              let last = draft.text.split(omittingEmptySubsequences: false, whereSeparator: \.isWhitespace).last,
              last.hasPrefix("@") else { return nil }
        return String(last.dropFirst())
    }

    var body: some View {
        if let mention {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(chat.companions.filter {
                        $0.id != chat.open && !draft.invite.bots.contains($0.id) &&
                        (mention.isEmpty || $0.name.localizedCaseInsensitiveContains(mention))
                    }) { bot in
                        Button("@" + bot.name) {
                            draft.invite.toggle(bot.id, bot: true)
                            draft.text.removeLast(mention.count + 1)
                        }.buttonStyle(CardButton())
                    }
                }
            }
        }
        if draft.invite.cavalry {
            if !hideOrkan {
                OrkanChoice(detail: draft.invite.teamName, edit: edit) { draft.invite.setOrkan(false) }
            }
        } else if !draft.invite.bots.isEmpty {
            let names = chat.companions.filter { draft.invite.bots.contains($0.id) }.map(\.name)
            HStack(spacing: 0) {
                Button(action: edit) {
                    Label(names.isEmpty ? "Bjud in bottar" : names.joined(separator: " + "), systemImage: "person.2")
                        .lineLimit(1).font(.subheadline.weight(.medium))
                        .padding(.leading, 14)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                Button { draft.invite.bots.removeAll() } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold))
                        .frame(width: 44, height: 44).contentShape(.rect)
                }.accessibilityLabel("Ta bort samarbetet")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.ink)
            .frost(Capsule(), white: 0.53)
        }
    }
}
