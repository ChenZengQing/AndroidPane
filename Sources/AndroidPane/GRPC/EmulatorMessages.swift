import Foundation

enum ImagePixelFormat: UInt32 {
    case png = 0
    case rgba8888 = 1
    case rgb888 = 2
}

struct ImageFormatMessage {
    var format: ImagePixelFormat = .rgba8888
    var width: UInt32 = 0
    var height: UInt32 = 0
    var display: UInt32 = 0

    func encode() -> RawProtobufMessage {
        var writer = ProtobufWriter()
        writer.writeUInt32(1, format.rawValue)
        writer.writeUInt32(3, width)
        writer.writeUInt32(4, height)
        writer.writeUInt32(5, display)
        return RawProtobufMessage(data: writer.data)
    }
}

enum ScreenRotation: UInt32, Sendable {
    case portrait = 0          // 0°
    case landscape = 1         // 90°
    case reversePortrait = 2   // 180°
    case reverseLandscape = 3  // -90° (270°)

    var isLandscape: Bool { self == .landscape || self == .reverseLandscape }
}

struct ScreenshotImage {
    var format: ImagePixelFormat = .png
    var rotation: ScreenRotation = .portrait
    var width: UInt32 = 0
    var height: UInt32 = 0
    var pixels: Data = Data()
    var seq: UInt32 = 0
    var timestampUs: UInt64 = 0

    static func decode(_ raw: RawProtobufMessage) throws -> ScreenshotImage {
        var reader = ProtobufReader(raw.data)
        var image = ScreenshotImage()
        while let tag = try reader.readTag() {
            switch (tag.field, tag.wire) {
            case (1, 2):
                let nested = try reader.readLengthDelimited()
                var nestedReader = ProtobufReader(nested)
                while let nestedTag = try nestedReader.readTag() {
                    switch (nestedTag.field, nestedTag.wire) {
                    case (1, 0):
                        image.format = ImagePixelFormat(rawValue: try nestedReader.readUInt32()) ?? .png
                    case (2, 2):
                        let rotBytes = try nestedReader.readLengthDelimited()
                        var rotReader = ProtobufReader(rotBytes)
                        while let rotTag = try rotReader.readTag() {
                            if rotTag.field == 1 && rotTag.wire == 0 {
                                image.rotation = ScreenRotation(rawValue: try rotReader.readUInt32()) ?? .portrait
                            } else {
                                try rotReader.skip(wire: rotTag.wire)
                            }
                        }
                    case (3, 0):
                        image.width = try nestedReader.readUInt32()
                    case (4, 0):
                        image.height = try nestedReader.readUInt32()
                    default:
                        try nestedReader.skip(wire: nestedTag.wire)
                    }
                }
            case (2, 0):
                let width = try reader.readUInt32()
                if image.width == 0 { image.width = width }
            case (3, 0):
                let height = try reader.readUInt32()
                if image.height == 0 { image.height = height }
            case (4, 2):
                image.pixels = try reader.readLengthDelimited()
            case (5, 0):
                image.seq = try reader.readUInt32()
            case (6, 0):
                image.timestampUs = try reader.readUInt64()
            default:
                try reader.skip(wire: tag.wire)
            }
        }
        return image
    }
}

struct KeyboardEventMessage {
    enum EventType: UInt32 {
        case keydown = 0
        case keyup = 1
        case keypress = 2
    }

    var eventType: EventType = .keypress
    var key: String = ""
    var text: String = ""

    func encode() -> RawProtobufMessage {
        var writer = ProtobufWriter()
        writer.writeUInt32(2, eventType.rawValue)
        writer.writeString(4, key)
        writer.writeString(5, text)
        return RawProtobufMessage(data: writer.data)
    }
}

struct TouchPointMessage {
    var x: Int32
    var y: Int32
    var identifier: Int32
    var pressure: Int32

    func encode() -> Data {
        var writer = ProtobufWriter()
        writer.writeInt32(1, x)
        writer.writeInt32(2, y)
        writer.writeInt32(3, identifier)
        writer.writeInt32(4, pressure)
        return writer.data
    }
}

struct TouchEventMessage {
    var touches: [TouchPointMessage]
    var display: Int32 = 0

    func encode() -> RawProtobufMessage {
        var writer = ProtobufWriter()
        for touch in touches {
            writer.writeMessage(1, touch.encode())
        }
        writer.writeInt32(2, display)
        return RawProtobufMessage(data: writer.data)
    }
}

enum VmRunStateValue: Int32 {
    case unknown = 0
    case running = 1
    case paused = 3
    case shutdown = 5
    case terminate = 7
}

struct VmRunStateMessage {
    var state: VmRunStateValue

    func encode() -> RawProtobufMessage {
        var writer = ProtobufWriter()
        writer.writeInt32(1, state.rawValue)
        return RawProtobufMessage(data: writer.data)
    }
}

struct ClipDataMessage {
    var text: String = ""

    func encode() -> RawProtobufMessage {
        var writer = ProtobufWriter()
        writer.writeString(1, text)
        return RawProtobufMessage(data: writer.data)
    }

    static func decode(_ raw: RawProtobufMessage) throws -> ClipDataMessage {
        var reader = ProtobufReader(raw.data)
        var clip = ClipDataMessage()
        while let tag = try reader.readTag() {
            if tag.field == 1 && tag.wire == 2 {
                clip.text = try reader.readString()
            } else {
                try reader.skip(wire: tag.wire)
            }
        }
        return clip
    }
}

struct EmulatorStatusMessage {
    var version: String = ""
    var booted: Bool = false
    var uptime: UInt64 = 0

    static func decode(_ raw: RawProtobufMessage) throws -> EmulatorStatusMessage {
        var reader = ProtobufReader(raw.data)
        var status = EmulatorStatusMessage()
        while let tag = try reader.readTag() {
            switch (tag.field, tag.wire) {
            case (1, 2):
                status.version = try reader.readString()
            case (2, 0):
                status.uptime = try reader.readUInt64()
            case (3, 0):
                status.booted = try reader.readBool()
            default:
                try reader.skip(wire: tag.wire)
            }
        }
        return status
    }
}
