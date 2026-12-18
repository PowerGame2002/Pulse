import CPulseSystem
import Foundation

/// Four-character codes used by the SMC for keys and data types.
public enum FourCC {
    public static func code(_ string: String) -> UInt32 {
        // Short strings are padded with spaces, as the SMC does ("ui8 ", "flt ").
        var bytes = Array(string.utf8.prefix(4))
        while bytes.count < 4 { bytes.append(0x20) }
        return bytes.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    public static func string(_ code: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((code >> UInt32($0)) & 0xff) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Decodes raw SMC bytes into a number, according to the SMC data type.
public enum SMCDecoder {
    /// Returns nil for types that are not plain numbers.
    public static func decode(type: String, bytes: [UInt8]) -> Double? {
        guard !bytes.isEmpty else { return nil }
        switch type {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            // The SMC stores floats in host (little-endian) order.
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ", "char":
            return Double(bytes[0])
        case "si8 ":
            return Double(Int8(bitPattern: bytes[0]))
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            return Double(bigEndianUInt(bytes, count: 2))
        case "si16":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(bigEndianUInt(bytes, count: 2))))
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            return Double(bigEndianUInt(bytes, count: 4))
        case "si32":
            guard bytes.count >= 4 else { return nil }
            return Double(Int32(bitPattern: UInt32(bigEndianUInt(bytes, count: 4))))
        default:
            return decodeFixedPoint(type: type, bytes: bytes)
        }
    }

    /// Fixed-point types: "spXY" (signed) and "fpXY" (unsigned), 16 bits,
    /// where Y (hex digit) is the number of fraction bits.
    private static func decodeFixedPoint(type: String, bytes: [UInt8]) -> Double? {
        let chars = Array(type)
        guard chars.count == 4, bytes.count >= 2,
              let fractionBits = Int(String(chars[3]), radix: 16) else { return nil }
        let raw = UInt16(bigEndianUInt(bytes, count: 2))
        let scale = Double(1 << fractionBits)
        switch (chars[0], chars[1]) {
        case ("s", "p"):
            return Double(Int16(bitPattern: raw)) / scale
        case ("f", "p"):
            return Double(raw) / scale
        default:
            return nil
        }
    }

    /// The inverse of `decode`, for the types fan control writes.
    public static func encode(type: String, value: Double) -> [UInt8]? {
        switch type {
        case "flt ":
            let bits = Float(value).bitPattern
            return [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
        case "ui8 ":
            return [UInt8(max(0, min(255, value.rounded())))]
        case "ui16":
            let raw = UInt16(max(0, min(65535, value.rounded())))
            return [UInt8(raw >> 8), UInt8(raw & 0xff)]
        default:
            let chars = Array(type)
            guard chars.count == 4, chars[0] == "f", chars[1] == "p",
                  let fractionBits = Int(String(chars[3]), radix: 16) else { return nil }
            let raw = UInt16(max(0, min(65535, (value * Double(1 << fractionBits)).rounded())))
            return [UInt8(raw >> 8), UInt8(raw & 0xff)]
        }
    }

    private static func bigEndianUInt(_ bytes: [UInt8], count: Int) -> UInt64 {
        bytes.prefix(count).reduce(0) { ($0 << 8) | UInt64($1) }
    }
}

/// A connection to the System Management Controller. Reading works for
/// everyone; `write` needs root (the fan helper).
public final class SMC {
    private let handle: OpaquePointer

    public init?() {
        guard let handle = pulse_smc_open() else { return nil }
        self.handle = handle
    }

    deinit {
        pulse_smc_close(handle)
    }

    public struct Value: Sendable {
        public let key: String
        public let type: String
        public let bytes: [UInt8]

        public var number: Double? { SMCDecoder.decode(type: type, bytes: bytes) }
    }

    public func read(_ key: String) -> Value? {
        var buffer = [UInt8](repeating: 0, count: 32)
        var size: UInt32 = 0
        var type: UInt32 = 0
        let ok = buffer.withUnsafeMutableBufferPointer { pointer in
            pulse_smc_read(handle, FourCC.code(key), pointer.baseAddress!, &size, &type)
        }
        guard ok else { return nil }
        return Value(key: key, type: FourCC.string(type), bytes: Array(buffer.prefix(Int(size))))
    }

    public func number(_ key: String) -> Double? {
        read(key)?.number
    }

    @discardableResult
    public func write(_ key: String, bytes: [UInt8]) -> Bool {
        bytes.withUnsafeBufferPointer { pointer in
            pulse_smc_write(handle, FourCC.code(key), pointer.baseAddress!, UInt32(bytes.count))
        }
    }

    /// Writes a number in the key's own type (fpe2, flt, ui8, ui16).
    @discardableResult
    public func write(_ key: String, number: Double) -> Bool {
        guard let current = read(key), let bytes = SMCDecoder.encode(type: current.type, value: number) else {
            return false
        }
        return write(key, bytes: bytes)
    }

    /// Every key the SMC exposes. Slow (one call per key): do it once.
    public func allKeys() -> [String] {
        guard let count = number("#KEY"), count > 0, count < 10_000 else { return [] }
        var keys: [String] = []
        keys.reserveCapacity(Int(count))
        for index in 0..<UInt32(count) {
            let code = pulse_smc_key_at_index(handle, index)
            if code != 0 {
                keys.append(FourCC.string(code))
            }
        }
        return keys
    }
}
