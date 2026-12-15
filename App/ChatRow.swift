import Foundation

/// En rad i chatten. Nyckeln är densamma från att Max trycker på skicka tills servern har sparat meddelandet,
/// så att bubblan som flyger upp är samma bubbla som sedan ligger kvar.
struct ChatRow: Identifiable, Equatable {
    enum Delivery { case sent, sending, failed }
    let id: String
    var message: Message
    var invite: CouncilInvite?
    var delivery: Delivery = .sent
    /// Bilderna som Max valde på telefonen. De visas härifrån även när servern har fått dem.
    var picked: [Photo] = []

    var mine: Bool { message.role == "user" }
    var isOpener: Bool { id.hasPrefix("opener-") }
    var photos: [Photo] { picked.isEmpty ? (message.files ?? []).map(Photo.init(file:)) : picked }

    /// Är meddelandet från servern samma som raden som väntar på att komma fram?
    func matches(_ saved: Message) -> Bool { saved.key.map { $0 == id } ?? (saved.text == message.text) }

    init(_ message: Message) {
        id = "server-\(message.id)"
        self.message = message
    }

    init(opener text: String) {
        id = "opener-\(UUID().uuidString)"
        message = Message(id: -1, bot: "", role: "assistant", text: text)
        delivery = .sent
    }

    init(draft text: String, picked: [Photo] = []) {
        id = UUID().uuidString
        message = Message(id: 0, bot: "", role: "user", text: text)
        delivery = .sending
        self.picked = picked
    }
}
