import SwiftUI

/// Översikt för "Pågår": väntande förslag, jobb som körs, aktiva bevakningar och senaste avslutade jobb.
struct OngoingView: View {
    let chat: ChatModel
    @State private var confirming: OngoingJob?
    @State private var viewing: RecentJob?
    @Environment(\.scenePhase) private var phase

    private var list: OngoingList { chat.ongoing }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !list.ready {
                        note("Pågår kommer när Butlern har uppdaterats.")
                    } else if let snapshot = list.snapshot {
                        let cards = snapshot.cards ?? []
                        if let problem = list.problem { note(problem) }

                        if !cards.isEmpty {
                            header("Väntar på dig")
                            VStack(spacing: 10) {
                                ForEach(cards) { card in
                                    CardView(card: card, chat: chat)
                                }
                            }
                        }

                        header("Jobb som körs").padding(.top, cards.isEmpty ? 0 : 14)
                        if snapshot.jobs.isEmpty {
                            note("Inget jobb körs just nu.")
                        } else {
                            jobGroup(snapshot.jobs, now: timeline.date)
                        }

                        header("Aktiva bevakningar").padding(.top, 14)
                        if snapshot.watches.isEmpty {
                            note("Inga bevakningar är igång just nu.")
                        } else {
                            watchGroup(snapshot.watches, now: timeline.date)
                        }

                        header("Senaste jobben").padding(.top, 14)
                        if snapshot.recent.isEmpty {
                            note("Inga avslutade jobb än.")
                        } else {
                            recentGroup(snapshot.recent, now: timeline.date)
                        }
                    } else if let problem = list.problem {
                        note(problem)
                    } else {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 60)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 44)
            }
            .refreshable { await list.load(from: chat.server) }
            .safeAreaBar(edge: .top, spacing: 0) { Color.clear.frame(height: 56) }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollBounceBehavior(.basedOnSize)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 118)
                    Color.black
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .foregroundStyle(.white)
        .animation(.smooth(duration: 0.3), value: list.snapshot)
        .task(id: phase == .active) {
            guard phase == .active else { return }
            await list.load(from: chat.server)
            // Håller listan färsk även om en händelse från servern skulle tappas på dåligt nät.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if !Task.isCancelled { await list.load(from: chat.server) }
            }
        }
        .alert("Stoppa jobbet?", isPresented: Binding { confirming != nil } set: { if !$0 { confirming = nil } }, presenting: confirming) { job in
            Button("Avbryt", role: .cancel) {}
            Button("Stoppa", role: .destructive) {
                Task { await list.stop(job, at: chat.server) }
            }
        } message: { job in
            Text("\"\(job.title)\" avbryts.")
        }
        .sheet(item: $viewing) { job in
            JobDetailSheet(job: job, chat: chat)
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 25, design: .serif))
            .shadow(color: .black.opacity(0.3), radius: 5)
            .padding(.horizontal, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .shadow(color: .black.opacity(0.35), radius: 4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
    }

    private func divider() -> some View {
        Rectangle().fill(Color.ink.opacity(0.1)).frame(height: 1).padding(.leading, 16)
    }

    private func jobGroup(_ jobs: [OngoingJob], now: Date) -> some View {
        VStack(spacing: 0) {
            ForEach(jobs) { job in
                if job.id != jobs.first?.id { divider() }
                OngoingJobRow(
                    job: job,
                    now: now,
                    busy: job.stopping == true || list.stopping.contains(job.id)
                ) {
                    confirming = job
                }
            }
        }
        .paper()
    }

    private func watchGroup(_ watches: [ActiveWatch], now: Date) -> some View {
        VStack(spacing: 0) {
            ForEach(watches) { watch in
                if watch.id != watches.first?.id { divider() }
                ActiveWatchRow(watch: watch, now: now)
            }
        }
        .paper()
    }

    private func recentGroup(_ jobs: [RecentJob], now: Date) -> some View {
        VStack(spacing: 0) {
            ForEach(jobs) { job in
                if job.id != jobs.first?.id { divider() }
                RecentJobRow(job: job, now: now) {
                    viewing = job
                }
            }
        }
        .paper()
    }
}

private struct OngoingJobRow: View {
    let job: OngoingJob
    let now: Date
    let busy: Bool
    let stop: () -> Void

    private var active: Bool { job.status == "pågår" || job.status == "granskas" || busy }

    private var subtitle: String {
        let elapsed = OngoingTime.elapsed(since: job.startedAt, now: now)
        let parts = [busy ? "Stoppar…" : job.stateText, job.detail, elapsed].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(job.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
                HStack(spacing: 6) {
                    if active {
                        ProgressView().tint(Color.ink).controlSize(.mini)
                    } else {
                        Image(systemName: "clock")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.ink.opacity(0.65))
                    }
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Color.ink.opacity(0.75))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Stoppa", action: stop)
                .buttonStyle(CardButton())
                .disabled(busy)
                .accessibilityLabel("Stoppa \(job.title)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct ActiveWatchRow: View {
    let watch: ActiveWatch
    let now: Date

    private var timing: String? {
        if watch.running { return watch.detail == "Kollar just nu" ? nil : "Kollar just nu" }
        func lower(_ value: String) -> String { value.prefix(1).lowercased() + value.dropFirst() }
        var parts: [String] = []
        if let last = watch.lastRun { parts.append("Senast \(lower(OngoingTime.when(last, now: now)))") }
        if let next = watch.nextRun { parts.append("Nästa \(lower(OngoingTime.when(next, now: now)))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(watch.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                if let error = watch.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Color.ink.opacity(0.85))
                        .lineLimit(2)
                } else if let detail = watch.detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.ink.opacity(0.8))
                        .lineLimit(2)
                }
                if let timing {
                    Text(timing)
                        .font(.caption)
                        .foregroundStyle(Color.ink.opacity(0.62))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if watch.running {
                ProgressView().tint(Color.ink).controlSize(.small).padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct RecentJobRow: View {
    let job: RecentJob
    let now: Date
    let open: () -> Void

    private var icon: String {
        switch job.status {
        case "klar": "checkmark"
        case "misslyckad": "exclamationmark.triangle"
        case "stoppad": "stop.circle"
        default: "bolt.slash"
        }
    }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(job.status == "klar" ? Color(red: 0.13, green: 0.44, blue: 0.35) :
                                        job.status == "misslyckad" ? Color(red: 0.66, green: 0.3, blue: 0.12) : Color.sign)
                    .frame(width: 20, alignment: .center)
                    .padding(.top, 2)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(job.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text("\(job.stateText) · \(OngoingTime.when(job.finishedAt, now: now))")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.ink.opacity(0.75))
                    if let detail = job.detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Color.ink.opacity(0.72))
                            .lineLimit(3)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.sign)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityHint("Visa hela svaret eller kör om")
    }
}

/// Visar hela svaret och bilderna från ett avslutat jobb, och låter Max köra om det.
struct JobDetailSheet: View {
    let job: RecentJob
    let chat: ChatModel
    @State private var busy = false
    @State private var copied = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private var bodyText: String {
        let raw = job.fullText ?? job.detail ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var subtitle: String {
        let parts = [job.stateText, job.meta, OngoingTime.when(job.finishedAt)].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Button("Stäng") { dismiss() }
                        .buttonStyle(CardButton())
                    Spacer()
                    if !bodyText.isEmpty {
                        Button(copied ? "Kopierat" : "Kopiera") {
                            UIPasteboard.general.string = RichText.plain(bodyText)
                            copied = true
                        }
                        .buttonStyle(CardButton())
                    }
                }
                .padding(.top, 8)

                VStack(alignment: .leading, spacing: 4) {
                    Text(job.title)
                        .font(.system(size: 26, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.ink.opacity(0.7))
                }

                if !bodyText.isEmpty {
                    Text(RichText.plain(bodyText))
                        .font(.body)
                        .foregroundStyle(Color.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(.white, in: .rect(cornerRadius: 16))
                } else {
                    Text("Ingen sammanfattning sparades för det här jobbet.")
                        .font(.subheadline)
                        .foregroundStyle(Color.ink.opacity(0.7))
                }

                if !job.photos.isEmpty {
                    PhotoPile(photos: job.photos, server: chat.server)
                }

                if let problem {
                    Text(problem).font(.subheadline.weight(.medium))
                }

                Button(action: retry) {
                    Text("Kör om")
                        .opacity(busy ? 0 : 1)
                        .overlay { if busy { ProgressView().tint(.white) } }
                }
                .buttonStyle(CardButton(dark: true, wide: true))
                .disabled(busy)
            }
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.medium, .large])
        .sheetPaper()
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }

    private func retry() {
        busy = true
        Task {
            problem = await chat.ongoing.retry(job, at: chat.server)
            busy = false
            if problem == nil { dismiss() }
        }
    }
}
