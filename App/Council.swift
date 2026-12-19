import SwiftUI

struct CouncilInvite: Equatable {
    var cavalry = false
    var models: [String] = []
    var bots: [String] = []
    var active: Bool { cavalry || !bots.isEmpty }
    var body: [String: Any] { ["cavalry": cavalry, "models": cavalry ? models : [], "bots": bots] }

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

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Orkan", isOn: $choice.cavalry)
                } footer: {
                    Text("Gäller nästa fråga. Modellerna får upp till sex tidigare meddelanden härifrån. De kan söka på webben. Samarbetet använder mer kvot.")
                }
                if choice.cavalry {
                    Section {
                        ForEach(CodeTeam.models) { model in
                            let picked = choice.models.contains(model.id)
                            Button {
                                choice.toggle(model.id, bot: false)
                            } label: {
                                row(Brain.displayName(model.id), picked)
                            }.disabled(!picked && choice.models.count == 2)
                        }
                    } header: {
                        Text(choice.models.isEmpty ? "Automatiskt team" : "Dina val")
                    } footer: {
                        Text("Chatten leder. Välj upp till två medhjälpare eller lämna valet till Butlern.")
                    }
                }
                let guests = chat.companions.filter { $0.id != chat.open }
                if !guests.isEmpty {
                    Section {
                        ForEach(guests) { bot in
                            let picked = choice.bots.contains(bot.id)
                            Button {
                                choice.toggle(bot.id, bot: true)
                            } label: {
                                row(bot.name, picked)
                            }.disabled(!picked && choice.bots.count == 2)
                        }
                    } header: {
                        Text("Bjud in bottar")
                    } footer: {
                        Text("Upp till två bottar får din nya fråga. Deras privata chattar stannar hos dem.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .navigationTitle("Samarbeta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klar") {
                        draft.invite = choice
                        dismiss()
                    }
                }
            }
        }
        .presentationBackground(.thinMaterial)
        .presentationDetents([.medium, .large])
    }

    private func row(_ name: String, _ picked: Bool) -> some View {
        HStack {
            Text(name)
            Spacer()
            if picked { Image(systemName: "checkmark") }
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
        .accessibilityValue(picked ? "Vald" : "")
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
        if draft.invite.active {
            let names = chat.companions.filter { draft.invite.bots.contains($0.id) }.map(\.name)
            let showOrkan = draft.invite.cavalry && !hideOrkan
            let parts = (showOrkan ? ["Orkan"] : []) + names
            if !parts.isEmpty {
                HStack(spacing: 12) {
                    Button(action: edit) {
                        Label(parts.joined(separator: " + "), systemImage: showOrkan ? "hurricane" : "sparkles")
                            .lineLimit(1).font(.subheadline)
                    }
                    .simultaneousGesture(LongPressGesture().onEnded { _ in edit() })
                    Button {
                        if hideOrkan { draft.invite.bots = [] }
                        else { draft.invite = CouncilInvite() }
                    } label: {
                        Image(systemName: "xmark").frame(width: 32, height: 32)
                    }.accessibilityLabel("Ta bort samarbetet")
                }
                .foregroundStyle(.white)
                .shadow(radius: 3)
            }
        }
    }
}
