import XCTest
@testable import Butlern

final class ServerTests: XCTestCase {
    func testLinkGivesAddressAndToken() {
        let server = Server(link: " https://exempel.ts.net:8443/pair?token=a%2Bb%3D \n")
        XCTAssertEqual(server?.base.absoluteString, "https://exempel.ts.net:8443")
        XCTAssertEqual(server?.token, "a+b=")
    }

    func testOtherLinksAreRefused() {
        for link in ["", "hej", "http://exempel.ts.net/pair?token=x", "https://exempel.ts.net/pair", "https://exempel.ts.net/?token=x"] {
            XCTAssertNil(Server(link: link), link)
        }
    }

    func testEventLines() {
        XCTAssertNil(ServerEvent(line: ": ping"))
        let event = ServerEvent(line: #"data: {"type":"message","bot":"butlern","message":{"id":7,"ts":1,"bot":"butlern","role":"assistant","text":"Hej","files":[]}}"#)
        XCTAssertEqual(event?.message?.text, "Hej")
        XCTAssertEqual(ServerEvent(line: #"data: {"type":"state","bot":"butlern","state":"work","turn":"work","doing":"Öppnar kalendern"}"#)?.doing, "Öppnar kalendern")
        XCTAssertNil(ServerEvent(line: #"data: {"type":"state","bot":"butlern","state":"idle","turn":null}"#)?.turn)
    }

    @MainActor func testTurnShowsWorkThenAnswer() async {
        let chat = ChatModel(demo: true)
        let server = Server(link: "https://127.0.0.1:1/pair?token=x")!
        await chat.handle(ServerEvent(line: #"data: {"type":"doing","bot":"butlern","text":"Kollar datorn"}"#)!, server)
        XCTAssertEqual(chat.working, "Kollar datorn")
        let reply = ServerEvent(line: #"data: {"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"Klart"}}"#)!
        await chat.handle(reply, server)
        await chat.handle(reply, server)
        XCTAssertNil(chat.working)
        XCTAssertEqual(chat.messages.filter { $0.id == 9 }.count, 1)
    }
}
