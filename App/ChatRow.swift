import Foundation

/// En rad i chatten. Nyckeln är densamma från att Max trycker på skicka tills servern har sparat meddelandet,
/// så att bubblan som flyger upp är samma bubbla som sedan ligger kvar.
struct ChatRow: Identifiable, Equatable {
    enum Delivery { case sent, sending, failed }
    let id: String
    var message: Message
    var delivery: Delivery = .sent

    var mine: Bool { message.role == "user" }

    init(_ message: Message) {
        id = "server-\(message.id)"
        self.message = message
    }

    init(draft text: String) {
        id = UUID().uuidString
        message = Message(id: 0, bot: Server.bot, role: "user", text: text)
        delivery = .sending
    }
}

extension ChatModel {
    /// Ett påhittat samtal, så att bygget kan filma rörelserna utan server.
    func playDemo() async {
        guard demo, rows.isEmpty else { return }
        merge([
            Message(id: 1, bot: Server.bot, role: "user", text: "När börjar jag imorgon?"),
            Message(id: 2, bot: Server.bot, role: "assistant", text: "08:05 med engelska. Du är ledig från lunch."),
        ])
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func event(_ json: String) { if let event = ServerEvent(line: "data: " + json) { handle(event) } }
        await wait(3)
        send("Vi behöver semester. Rom i mars?")
        await wait(0.4)
        event(#"{"type":"message","bot":"butlern","message":{"id":3,"bot":"butlern","role":"user","text":"Vi behöver semester. Rom i mars?"}}"#)
        event(#"{"type":"state","bot":"butlern","turn":"dots"}"#)
        await wait(2.5)
        event(#"{"type":"doing","bot":"butlern","text":"Öppnar kalendern"}"#)
        await wait(5)
        event(#"{"type":"doing","bot":"butlern","text":"Söker på nätet"}"#)
        await wait(5)
        event(#"{"type":"message","bot":"butlern","message":{"id":4,"bot":"butlern","role":"assistant","text":"Vecka 10 är tom i kalendern. Direktflyg fredag till måndag finns, och det brukar vara runt 16 grader. Ska jag leta hotell nära Trastevere?"}}"#)
        event(#"{"type":"state","bot":"butlern","turn":null}"#)
    }
}
