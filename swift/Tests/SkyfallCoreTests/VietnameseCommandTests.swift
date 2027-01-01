import Foundation
import Testing
@testable import SkyfallCore

/// Commands said in Vietnamese and read as the English ones.
@Suite struct VietnameseCommandTests {
    @Test("A command in Vietnamese is the English one", arguments: [
        ("cuộn xuống", Command.scroll(.down, amount: 1)), ("Cuộn xuống một chút.", .scroll(.down, amount: 1)),
        ("cuộn xuống nhiều", .scroll(.down, amount: 5)), ("cuộn lên", .scroll(.up, amount: 1)),
        ("cuộn lên nhiều", .scroll(.up, amount: 5)), ("lại lần nữa", .repeatLast), ("thêm", .repeatLast),
        ("mở tab mới", .newTab), ("tab mới", .newTab), ("đóng tab", .closeTab), ("đóng thẻ này", .closeTab),
        ("tab tiếp theo", .nextTab), ("tab trước", .prevTab), ("cửa sổ mới", .newWindow),
        ("đóng cửa sổ", .closeWindow(name: nil)), ("quay lại", .back), ("tiến tới", .forward),
        ("tải lại trang", .reload), ("hoàn tác", .undo), ("làm lại", .redo),
        ("sao chép", .copy), ("dán", .paste), ("cắt", .cut), ("chọn tất cả", .selectAll),
        ("lưu", .save), ("in trang này", .print), ("in ra", .print), ("phóng to", .zoomIn), ("thu nhỏ", .zoomOut),
        ("kích thước thật", .actualSize), ("tìm hóa đơn", .find(text: "hóa đơn")),
        ("tìm hóa đơn trên trang này", .find(text: "hóa đơn")),
        ("đóng Safari", .quitApp(name: "safari")), ("thoát khỏi Safari", .quitApp(name: "safari")),
        ("đóng ứng dụng", .quitApp(name: "")), ("đâu là nút Gửi", .point(target: "nút gửi")),
        ("Làm ơn, cuộn xuống", .scroll(.down, amount: 1)),
        ("dừng lại", .sessionControl(verb: "stop")), ("khoan đã", .sessionControl(verb: "stop")),
    ])
    func commands(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
        #expect(parseRequest(said.decomposedStringWithCanonicalMapping) == .single(command))
    }

    @Test("Typed without the diacritics", arguments: [
        ("cuon xuong", Command.scroll(.down, amount: 1)), ("tai lai trang", .reload),
        ("hoan tac", .undo), ("nhan phim cach", .press(KeyCombo(machine: "space")!)),
    ])
    func bare(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
    }

    @Test("Show me points, and English \"in\" is not Print")
    func pointingAndEnglish() {
        #expect(parseRequest("cho tôi xem nút Gửi") == .single(.point(target: "nút gửi")))
        #expect(parseRequest("In.") == nil)
        #expect(parseRequest("just in") == nil)
    }

    // A second request after a two-word joiner is left to the model, not
    // typed as text; a two-word field name is not text to type either.
    @Test("Two-word joiners and fields", arguments: [
        "gõ xin chào sau đó nhấn Enter", "gõ xin chào tiếp theo nhấn Enter",
        "gõ mật khẩu", "tìm địa chỉ",
    ])
    func joinersAndFields(said: String) {
        #expect(parseRequest(said) == nil, "\(said)")
    }

    @Test("The lists say each thing once")
    func lists() {
        let commands = Language.vietnamese.commands
        #expect(commands.repeated.isEmpty, "\(commands.repeated)")
    }

    @Test("A key by its Vietnamese name, or its English one", arguments: [
        ("nhấn Enter", "return"), ("nhấn phím Escape", "escape"), ("nhấn phím cách", "space"),
        ("nhấn mũi tên xuống", "down"), ("nhấn cmd+t", "cmd+t"), ("nhấn 7", "7"),
    ])
    func keys(said: String, key: String) throws {
        #expect(parseRequest(said) == .single(.press(try #require(KeyCombo(machine: key)))))
    }
}
