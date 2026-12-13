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
        message = Message(id: 0, bot: "", role: "user", text: text)
        delivery = .sending
    }
}
