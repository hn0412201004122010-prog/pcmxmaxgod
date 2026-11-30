//
//  WireProtocol.swift
//  PCMxMaxGod
//
//  Framing shared by the app and the broadcast extension. Both targets
//  compile this file; keep it dependency-free so it stays usable from the
//  extension's restricted environment.
//

import Foundation

enum MessageType: UInt8 {
    case hello       = 0x01
    case helloAck    = 0x02
    case video       = 0x10
    case videoConfig = 0x11
    case audio       = 0x20
    case audioConfig = 0x21
    case touch       = 0x30
    case key         = 0x40
    case ping        = 0xF0
    case pong        = 0xF1
    case bye         = 0xFF
}

struct Frame {
    static let magic: UInt8 = 0xA7
    static let headerSize = 16
    static let maxPayload = 4 * 1024 * 1024

    let type: MessageType
    let ptsMs: UInt32
    let payload: Data

    init(type: MessageType, ptsMs: UInt32, payload: Data = Data()) {
        self.type = type
        self.ptsMs = ptsMs
        self.payload = payload
    }

    /// Serialise to the 16-byte header plus payload.
    func encode() -> Data {
        var out = Data(capacity: Frame.headerSize + payload.count)
        out.append(Frame.magic)
        out.append(type.rawValue)
        out.append(contentsOf: [0, 0])                       // flags
        out.append(contentsOf: Frame.be32(ptsMs))
        out.append(contentsOf: Frame.be32(UInt32(payload.count)))
        out.append(contentsOf: [0, 0, 0, 0])                 // reserved
        out.append(payload)
        return out
    }

    static func be32(_ value: UInt32) -> [UInt8] {
        [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF),
        ]
    }

    static func readBE32(_ bytes: UnsafePointer<UInt8>) -> UInt32 {
        (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16)
            | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
    }
}

/// Accumulates bytes off a stream and hands back complete frames.
///
/// TCP gives no message boundaries, so a single read can contain half a
/// frame or three frames plus a partial. This buffer exists to make that
/// the caller's problem exactly once.
final class FrameDecoder {
    private var buffer = Data()

    func append(_ chunk: Data) {
        buffer.append(chunk)
    }

    /// Pull the next complete frame, or nil when more bytes are needed.
    func next() throws -> Frame? {
        guard buffer.count >= Frame.headerSize else { return nil }

        let bytes = [UInt8](buffer.prefix(Frame.headerSize))
        guard bytes[0] == Frame.magic else {
            throw WireError.badMagic(bytes[0])
        }
        guard let type = MessageType(rawValue: bytes[1]) else {
            throw WireError.unknownType(bytes[1])
        }

        let pts = (UInt32(bytes[4]) << 24) | (UInt32(bytes[5]) << 16)
            | (UInt32(bytes[6]) << 8) | UInt32(bytes[7])
        let length = (UInt32(bytes[8]) << 24) | (UInt32(bytes[9]) << 16)
            | (UInt32(bytes[10]) << 8) | UInt32(bytes[11])

        guard length <= UInt32(Frame.maxPayload) else {
            throw WireError.payloadTooLarge(length)
        }

        let total = Frame.headerSize + Int(length)
        guard buffer.count >= total else { return nil }

        let payload = buffer.subdata(in: Frame.headerSize..<total)
        buffer.removeSubrange(0..<total)
        return Frame(type: type, ptsMs: pts, payload: payload)
    }
}

enum WireError: Error, CustomStringConvertible {
    case badMagic(UInt8)
    case unknownType(UInt8)
    case payloadTooLarge(UInt32)

    var description: String {
        switch self {
        case .badMagic(let b):       return "bad magic byte 0x\(String(b, radix: 16))"
        case .unknownType(let b):    return "unknown message type 0x\(String(b, radix: 16))"
        case .payloadTooLarge(let n): return "payload of \(n) bytes exceeds the 4 MiB cap"
        }
    }
}
