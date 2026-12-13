import Foundation
import Observation

@MainActor @Observable
final class ChatModel {
    private(set) var server: Server?
    private(set) var rows: [ChatRow] = []
    private(set) var working = false
    /// Vad Butlern gör just nu, om han har sagt det.
    private(set) var doing: String?
    /// Raden som stararna ska landa på.
    private(set) var landing: ChatRow.ID?
    /// Raden som just lyfte från skrivfältet.
    private(set) var flying: ChatRow.ID?
    var problem: String?
    let demo: Bool

    var paired: Bool { server != nil || demo }

    init(demo: Bool = false) {
        self.demo = demo
        if !demo { server = Keychain.load() }
    }

    func pair(_ link: String) async {
        guard let candidate = Server(link: link) else {
            problem = "Det där är inte länken från Butlern. Skriv /app till honom och kopiera hela länken."
            return
        }
        do {
            merge(try await candidate.messages())
            problem = nil
            Keychain.save(candidate)
            server = candidate
        } catch { show(error) }
    }

    /// Följer servern så länge appen syns och ansluter igen om det bryts.
    func follow() async {
        guard let server, !demo else { return }
        while !Task.isCancelled {
            do {
                let lines = try await server.events()
                merge(try await server.messages())
                problem = nil
                rest()
                await server.markRead()
                for try await line in lines {
                    guard let event = ServerEvent(line: line) else { continue }
                    handle(event)
                    if event.type == "message", event.message?.role == "assistant" { await server.markRead() }
                }
            } catch {
                if Task.isCancelled { return }
                show(error)
                if self.server == nil { return }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func handle(_ event: ServerEvent) {
        guard event.bot == Server.bot else { return }
        switch event.type {
        case "message":
            if let message = event.message { receive(message) }
        case "state":
            switch event.turn {
            case "dots":
                landing = nil
                working = true
                doing = nil
            case "work":
                // Svaret kan redan ha kommit, då ska flocken inte lyfta igen.
                guard landing == nil else { return }
                working = true
                doing = event.doing ?? doing ?? "Jobbar på det"
            default: rest()
            }
        case "doing":
            if working, let text = event.text { doing = text }
        default: break
        }
    }

    private func receive(_ message: Message) {
        guard !rows.contains(where: { $0.delivery == .sent && $0.message.id == message.id }) else { return }
        if message.role == "user", let index = rows.firstIndex(where: { $0.delivery != .sent && $0.message.text == message.text }) {
            rows[index].message = message
            rows[index].delivery = .sent
            return
        }
        let row = ChatRow(message)
        if message.role == "assistant" {
            if working { landing = row.id }
            rest()
        }
        rows.append(row)
    }

    /// Byter till serverns meddelanden utan att rader som redan syns får nya nycklar.
    func merge(_ messages: [Message]) {
        var waiting = rows.filter { $0.delivery != .sent }
        let known = Dictionary(rows.filter { $0.delivery == .sent }.map { ($0.message.id, $0) }, uniquingKeysWith: { first, _ in first })
        let saved = messages.map { message -> ChatRow in
            if let row = known[message.id] { return row }
            if message.role == "user", let index = waiting.firstIndex(where: { $0.message.text == message.text }) {
                var row = waiting.remove(at: index)
                row.message = message
                row.delivery = .sent
                return row
            }
            return ChatRow(message)
        }
        rows = saved + waiting
    }

    func send(_ text: String) {
        let row = ChatRow(draft: text)
        flying = row.id
        rows.append(row)
        deliver(row)
    }

    func retry(_ row: ChatRow) {
        guard let index = rows.firstIndex(where: { $0.id == row.id && $0.delivery == .failed }) else { return }
        rows[index].delivery = .sending
        deliver(rows[index])
    }

    private func deliver(_ row: ChatRow) {
        guard let server else { return }
        Task {
            do {
                try await server.send(row.message.text)
                problem = nil
            } catch {
                if let index = rows.firstIndex(where: { $0.id == row.id && $0.delivery == .sending }) {
                    rows[index].delivery = .failed
                }
                show(error)
            }
        }
    }

    func landed(_ id: ChatRow.ID) {
        if landing == id { landing = nil }
    }

    private func rest() {
        working = false
        doing = nil
    }

    func unpair() {
        Keychain.save(nil)
        server = nil
        rows = []
        landing = nil
        rest()
    }

    private func show(_ error: Error) {
        switch error {
        case ServerError.login:
            unpair()
            problem = "Länken gäller inte längre. Skriv /app till Butlern och klistra in den nya."
        case ServerError.refused(let reason): problem = reason
        default: problem = "Når inte Butlern. Är Tailscale på?"
        }
    }
}
