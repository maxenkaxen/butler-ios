import Foundation
import Observation

@MainActor @Observable
final class ChatModel {
    private(set) var server: Server?
    private(set) var messages: [Message] = []
    /// Vad Butlern gör just nu, eller nil när han är klar.
    private(set) var working: String?
    var problem: String?
    private let demo: Bool

    var paired: Bool { server != nil || demo }

    init(demo: Bool = false) {
        self.demo = demo
        guard !demo else {
            messages = [
                Message(id: 1, bot: "butlern", role: "user", text: "När börjar jag imorgon?"),
                Message(id: 2, bot: "butlern", role: "assistant", text: "08:05 med engelska. Du är ledig från lunch."),
                Message(id: 3, bot: "butlern", role: "user", text: "Rom i mars, vad finns?"),
            ]
            working = "Söker på nätet"
            return
        }
        server = Keychain.load()
    }

    func pair(_ link: String) async {
        guard let candidate = Server(link: link) else {
            problem = "Det där är inte länken från Butlern. Skriv /app till honom och kopiera hela länken."
            return
        }
        do {
            messages = try await candidate.messages()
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
                messages = try await server.messages()
                problem = nil
                working = nil
                await server.markRead()
                for try await line in lines {
                    if let event = ServerEvent(line: line) { await handle(event, server) }
                }
            } catch {
                if Task.isCancelled { return }
                show(error)
                if self.server == nil { return }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func handle(_ event: ServerEvent, _ server: Server) async {
        guard event.bot == Server.bot else { return }
        switch event.type {
        case "message":
            guard let message = event.message, !messages.contains(where: { $0.id == message.id }) else { return }
            messages.append(message)
            if message.role == "assistant" {
                working = nil
                await server.markRead()
            }
        case "state":
            switch event.turn {
            case "dots": working = "Tänker"
            case "work": working = event.doing ?? "Jobbar på det"
            default: working = nil
            }
        case "doing":
            if let text = event.text { working = text }
        default: break
        }
    }

    /// Sant om servern tog emot meddelandet.
    func send(_ text: String) async -> Bool {
        guard let server else { return false }
        do {
            try await server.send(text)
            problem = nil
            return true
        } catch {
            show(error)
            return false
        }
    }

    func unpair() {
        Keychain.save(nil)
        server = nil
        messages = []
        working = nil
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
