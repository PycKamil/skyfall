import Foundation

struct FlareError: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

extension Data {
    func little<T: FixedWidthInteger>(_ offset: Int, _: T.Type) throws -> T {
        guard offset >= 0, offset + MemoryLayout<T>.size <= count else { throw FlareError("the file is cut off") }
        var value: T = 0
        for i in 0..<MemoryLayout<T>.size { value |= T(truncatingIfNeeded: self[startIndex + offset + i]) << (8 * i) }
        return value
    }
}

/// Reads the pickle in a PyTorch checkpoint, which says which tensor lies where. It is read as data: only the few opcodes
/// and names such a file needs are known, and nothing is ever run. Objects of the training program become `.other`.
struct Pickle {
    enum Kind { case half, float, long
        var size: Int { switch self { case .half: 2; case .float: 4; case .long: 8 } }
    }
    struct Storage { var type: Kind; var key: String }
    struct Tensor { var storage: Storage; var offset: Int; var shape: [Int] }
    /// A class: the pickle fills a dictionary after it has been remembered.
    final class Dict { var items: [String: Value] = [:] }
    indirect enum Value {
        case none, mark, other
        case int(Int), text(String), name(String), tuple([Value]), dict(Dict), storage(Storage), tensor(Tensor)
    }

    private let data: Data
    private var at = 0
    private var stack: [Value] = []
    private var memo: [Int: Value] = [:]

    init(_ data: Data) { self.data = data }

    private mutating func number<T: FixedWidthInteger>(_ type: T.Type) throws -> Int {
        defer { at += MemoryLayout<T>.size }
        return Int(try data.little(at, type))
    }
    private mutating func text(_ count: Int) throws -> String {
        guard count >= 0, at + count <= data.count else { throw FlareError("the pickle is cut off") }
        defer { at += count }
        return String(decoding: data[data.startIndex + at ..< data.startIndex + at + count], as: UTF8.self)
    }
    private mutating func line() throws -> String {
        guard let end = data[(data.startIndex + at)...].firstIndex(of: 10) else { throw FlareError("the pickle is cut off") }
        let line = try text(end - data.startIndex - at)
        at += 1
        return line
    }
    private mutating func pop() throws -> Value {
        guard let value = stack.popLast() else { throw FlareError("bad pickle: empty stack") }
        return value
    }
    private mutating func pop(_ count: Int) throws -> [Value] {
        guard stack.count >= count else { throw FlareError("bad pickle: empty stack") }
        defer { stack.removeLast(count) }
        return Array(stack.suffix(count))
    }
    private mutating func popToMark() throws -> [Value] {
        guard let mark = stack.lastIndex(where: { if case .mark = $0 { true } else { false } }) else {
            throw FlareError("bad pickle: no mark")
        }
        defer { stack.removeSubrange(mark...) }
        return Array(stack[(mark + 1)...])
    }

    mutating func load() throws -> Value {
        while true {
            let op = try number(UInt8.self)
            switch op {
            case 0x80: at += 1 // PROTO
            case 0x2E: return try pop() // STOP
            case 0x28: stack.append(.mark)
            case 0x7D: stack.append(.dict(Dict()))
            case 0x29: stack.append(.tuple([]))
            case 0x5D: stack.append(.other) // EMPTY_LIST: nothing needed is in one
            case 0x4E: stack.append(.none)
            case 0x88: stack.append(.int(1))
            case 0x89: stack.append(.int(0))
            case 0x4A: stack.append(.int(try number(Int32.self)))
            case 0x4B: stack.append(.int(try number(UInt8.self)))
            case 0x4D: stack.append(.int(try number(UInt16.self)))
            case 0x8A: // LONG1
                let count = try number(UInt8.self)
                guard count <= 8, at + count <= data.count else { throw FlareError("bad pickle: long number") }
                var value: Int64 = 0
                for i in 0..<count { value |= Int64(data[data.startIndex + at + i]) << (8 * i) }
                if count > 0, count < 8, data[data.startIndex + at + count - 1] & 0x80 != 0 { value -= 1 << (8 * count) }
                at += count
                stack.append(.int(Int(value)))
            case 0x47: at += 8; stack.append(.other) // BINFLOAT
            case 0x58: let count = try number(UInt32.self); stack.append(.text(try text(count)))
            case 0x63: let module = try line(); stack.append(.name(module + "." + (try line())))
            case 0x71: let slot = try number(UInt8.self); memo[slot] = try top()
            case 0x72: let slot = try number(UInt32.self); memo[slot] = try top()
            case 0x68: let slot = try number(UInt8.self); stack.append(try known(slot))
            case 0x6A: let slot = try number(UInt32.self); stack.append(try known(slot))
            case 0x74: let items = try popToMark(); stack.append(.tuple(items))
            case 0x85, 0x86, 0x87: let items = try pop(op - 0x84); stack.append(.tuple(items))
            case 0x61: _ = try pop() // APPEND
            case 0x65: _ = try popToMark() // APPENDS
            case 0x73: let pair = try pop(2); try set(pair)
            case 0x75: let pairs = try popToMark(); try set(pairs)
            case 0x62: _ = try pop() // BUILD: only attributes such as _metadata
            case 0x51:
                let id = try pop()
                stack.append((try? Self.storage(id)).map(Value.storage) ?? .other)
            case 0x52: let call = try pop(2); stack.append((try? Self.build(call[0], call[1])) ?? .other)
            case 0x81: _ = try pop(2); stack.append(.other) // NEWOBJ
            case 0x8F: stack.append(.other) // EMPTY_SET
            case 0x90: _ = try popToMark() // ADDITEMS
            case 0x8C: let count = try number(UInt8.self); stack.append(.text(try text(count)))
            case 0x43: let count = try number(UInt8.self); _ = try text(count); stack.append(.other) // SHORT_BINBYTES
            case 0x42: let count = try number(UInt32.self); _ = try text(count); stack.append(.other) // BINBYTES
            case 0x6C: _ = try popToMark(); stack.append(.other) // LIST
            case 0x30: _ = try pop()
            default: throw FlareError("unknown pickle opcode \(String(op, radix: 16)) at \(at - 1)")
            }
        }
    }

    private func top() throws -> Value {
        guard let value = stack.last else { throw FlareError("bad pickle: empty stack") }
        return value
    }
    private func known(_ slot: Int) throws -> Value {
        guard let value = memo[slot] else { throw FlareError("bad pickle: nothing at \(slot)") }
        return value
    }
    private func set(_ pairs: [Value]) throws {
        guard pairs.count % 2 == 0 else { throw FlareError("bad pickle: no dictionary") }
        guard case .dict(let dict) = try top() else {
            if case .other = try top() { return }
            throw FlareError("bad pickle: no dictionary")
        }
        for i in stride(from: 0, to: pairs.count, by: 2) {
            if case .text(let key) = pairs[i] { dict.items[key] = pairs[i + 1] }
        }
    }
    private static func storage(_ id: Value) throws -> Storage {
        guard case .tuple(let id) = id, id.count >= 3, case .name(let type) = id[1], case .text(let key) = id[2] else {
            throw FlareError("bad pickle: storage")
        }
        let kinds: [String: Kind] = ["torch.HalfStorage": .half, "torch.FloatStorage": .float, "torch.LongStorage": .long]
        guard let kind = kinds[type] else { throw FlareError("\(type) is not supported") }
        return Storage(type: kind, key: key)
    }
    private static func build(_ what: Value, _ arguments: Value) throws -> Value {
        guard case .name(let name) = what, case .tuple(let given) = arguments else { throw FlareError("bad pickle: call") }
        if name == "collections.OrderedDict" { return .dict(Dict()) }
        guard name == "torch._utils._rebuild_tensor_v2", given.count >= 4, case .storage(let storage) = given[0],
              case .int(let offset) = given[1], let shape = ints(given[2]), let strides = ints(given[3]) else {
            throw FlareError("\(name) is not supported")
        }
        var next = 1
        for (size, stride) in zip(shape, strides).reversed() {
            guard size == 1 || stride == next else { throw FlareError("a tensor is not contiguous") }
            next *= size
        }
        return .tensor(Tensor(storage: storage, offset: offset, shape: shape))
    }
    private static func ints(_ value: Value) -> [Int]? {
        guard case .tuple(let items) = value else { return nil }
        let numbers = items.compactMap { if case .int(let n) = $0 { n } else { nil } }
        return numbers.count == items.count ? numbers : nil
    }
}
