import Foundation
import GRPCCore

enum ProtobufWireError: Error {
    case truncated
    case invalidVarint
    case unsupportedWireType(UInt8)
}

struct ProtobufWriter {
    private(set) var data = Data()

    mutating func writeVarint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            data.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        data.append(UInt8(v))
    }

    mutating func writeTag(field: Int, wire: UInt8) {
        writeVarint(UInt64(field << 3) | UInt64(wire))
    }

    mutating func writeInt32(_ field: Int, _ value: Int32) {
        guard value != 0 else { return }
        writeTag(field: field, wire: 0)
        writeVarint(UInt64(bitPattern: Int64(value)))
    }

    mutating func writeUInt32(_ field: Int, _ value: UInt32) {
        guard value != 0 else { return }
        writeTag(field: field, wire: 0)
        writeVarint(UInt64(value))
    }

    mutating func writeBool(_ field: Int, _ value: Bool) {
        guard value else { return }
        writeTag(field: field, wire: 0)
        writeVarint(1)
    }

    mutating func writeString(_ field: Int, _ value: String) {
        guard !value.isEmpty else { return }
        writeBytes(field, Data(value.utf8))
    }

    mutating func writeBytes(_ field: Int, _ value: Data) {
        guard !value.isEmpty else { return }
        writeTag(field: field, wire: 2)
        writeVarint(UInt64(value.count))
        data.append(value)
    }

    mutating func writeMessage(_ field: Int, _ value: Data) {
        writeTag(field: field, wire: 2)
        writeVarint(UInt64(value.count))
        data.append(value)
    }

    var bytes: [UInt8] { Array(data) }
}

struct ProtobufReader {
    private let data: Data
    private var offset: Int = 0

    init(_ data: Data) {
        self.data = data
    }

    init(_ bytes: [UInt8]) {
        self.data = Data(bytes)
    }

    var isAtEnd: Bool { offset >= data.count }

    mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift = 0
        while true {
            guard offset < data.count else { throw ProtobufWireError.truncated }
            let byte = data[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 {
                return result
            }
            shift += 7
            if shift > 63 { throw ProtobufWireError.invalidVarint }
        }
    }

    mutating func readTag() throws -> (field: Int, wire: UInt8)? {
        if isAtEnd { return nil }
        let tag = try readVarint()
        return (Int(tag >> 3), UInt8(tag & 0x7))
    }

    mutating func readLengthDelimited() throws -> Data {
        let length = Int(try readVarint())
        guard length >= 0, offset + length <= data.count else { throw ProtobufWireError.truncated }
        let slice = data.subdata(in: offset..<(offset + length))
        offset += length
        return slice
    }

    mutating func skip(wire: UInt8) throws {
        switch wire {
        case 0:
            _ = try readVarint()
        case 1:
            guard offset + 8 <= data.count else { throw ProtobufWireError.truncated }
            offset += 8
        case 2:
            _ = try readLengthDelimited()
        case 5:
            guard offset + 4 <= data.count else { throw ProtobufWireError.truncated }
            offset += 4
        default:
            throw ProtobufWireError.unsupportedWireType(wire)
        }
    }

    mutating func readInt32() throws -> Int32 {
        Int32(truncatingIfNeeded: try readVarint())
    }

    mutating func readUInt32() throws -> UInt32 {
        UInt32(truncatingIfNeeded: try readVarint())
    }

    mutating func readUInt64() throws -> UInt64 {
        try readVarint()
    }

    mutating func readBool() throws -> Bool {
        try readVarint() != 0
    }

    mutating func readString() throws -> String {
        String(decoding: try readLengthDelimited(), as: UTF8.self)
    }
}

struct RawProtobufMessage: Sendable {
    var data: Data
}

struct RawProtobufSerializer: MessageSerializer {
    func serialize<Bytes: GRPCContiguousBytes>(_ message: RawProtobufMessage) throws -> Bytes {
        Bytes(message.data)
    }
}

struct RawProtobufDeserializer: MessageDeserializer {
    func deserialize<Bytes: GRPCContiguousBytes>(_ serializedMessageBytes: Bytes) throws -> RawProtobufMessage {
        var data = Data()
        serializedMessageBytes.withUnsafeBytes { buffer in
            data.append(contentsOf: buffer)
        }
        return RawProtobufMessage(data: data)
    }
}

enum EmptyMessage {
    static let raw = RawProtobufMessage(data: Data())
}
