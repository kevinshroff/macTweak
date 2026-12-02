import CSMC
import Foundation

/// An error talking to the System Management Controller.
public struct SMCError: Error, CustomStringConvertible, Sendable {
    public enum Kind: Sendable {
        case unavailable
        case notPrivileged
        case keyNotFound
        case badValue
        case io
        case firmware
    }

    public let kind: Kind
    public let key: String
    public let code: Int

    public var description: String {
        switch kind {
        case .unavailable: return "The SMC is unavailable (0x\(String(code, radix: 16)))"
        case .notPrivileged: return "Writing \(key) requires root"
        case .keyNotFound: return "SMC key \(key) does not exist"
        case .badValue: return "Invalid value for SMC key \(key)"
        case .io: return "SMC I/O error on \(key) (0x\(String(UInt32(truncatingIfNeeded: code), radix: 16)))"
        case .firmware: return "SMC rejected \(key) (result \(code))"
        }
    }
}

/// A raw value read from the SMC together with its type.
public struct SMCValue: Sendable {
    public let key: String
    public let type: String
    public let bytes: [UInt8]

    /// Decodes the numeric types Apple Silicon and Intel Macs use.
    public var doubleValue: Double? {
        switch type {
        case "flt ":
            guard bytes.count == 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ", "flag":
            return bytes.first.map(Double.init)
        case "ui16":
            guard bytes.count == 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case "ui32":
            guard bytes.count == 4 else { return nil }
            return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
        case "sp78":
            guard bytes.count == 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        case "fpe2":
            guard bytes.count == 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        default:
            return nil
        }
    }
}

/// A connection to the AppleSMC user client. Reads work for any user; writes require root.
/// All calls are serialized, so one instance can be shared across threads.
public final class SMC: @unchecked Sendable {
    // IOReturn values that Swift cannot import from the IOKit macros.
    private static let ioReturnNotPrivileged = Int32(bitPattern: 0xE000_02C1)
    private static let ioReturnNotPermitted = Int32(bitPattern: 0xE000_02E2)
    private static let firmwareKeyNotFound: UInt8 = 0x84

    private let connection: io_connect_t
    private var infoCache: [UInt32: SMCKeyInfo] = [:]
    private let lock = NSLock()

    public init() throws {
        var connection: io_connect_t = 0
        let result = SMCOpen(&connection)
        guard result == KERN_SUCCESS else {
            throw SMCError(kind: .unavailable, key: "", code: Int(result))
        }
        self.connection = connection
    }

    deinit {
        SMCClose(connection)
    }

    // MARK: Key codes

    public static func code(_ key: String) -> UInt32 {
        key.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
    }

    public static func name(_ code: UInt32) -> String {
        let bytes = [UInt8(code >> 24 & 0xFF), UInt8(code >> 16 & 0xFF), UInt8(code >> 8 & 0xFF), UInt8(code & 0xFF)]
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: Reading

    public func exists(_ key: String) -> Bool {
        (try? info(key)) != nil
    }

    public func info(_ key: String) throws -> SMCKeyInfo {
        lock.lock()
        defer { lock.unlock() }
        return try infoLocked(Self.code(key), key)
    }

    public func read(_ key: String) throws -> SMCValue {
        let code = Self.code(key)
        lock.lock()
        defer { lock.unlock() }
        let info = try infoLocked(code, key)
        var buffer = [UInt8](repeating: 0, count: 32)
        var result: UInt8 = 0
        let status = buffer.withUnsafeMutableBufferPointer { SMCReadKey(connection, code, info, $0.baseAddress, &result) }
        try check(status, result, key)
        let size = min(Int(info.dataSize), buffer.count)
        return SMCValue(key: key, type: Self.name(info.dataType), bytes: Array(buffer.prefix(size)))
    }

    /// Reads a key and decodes it as a number, or returns nil if it is missing or not numeric.
    public func number(_ key: String) -> Double? {
        (try? read(key))?.doubleValue
    }

    /// Lists every key the SMC exposes.
    public func allKeys() throws -> [String] {
        guard let count = number("#KEY"), count > 0 else { return [] }
        lock.lock()
        defer { lock.unlock() }
        var keys: [String] = []
        keys.reserveCapacity(Int(count))
        for index in 0..<UInt32(count) {
            var code: UInt32 = 0
            var result: UInt8 = 0
            if SMCGetKeyAtIndex(connection, index, &code, &result) == KERN_SUCCESS, result == 0 {
                keys.append(Self.name(code))
            }
        }
        return keys
    }

    // MARK: Writing (root only)

    public func write(_ key: String, bytes: [UInt8]) throws {
        let code = Self.code(key)
        lock.lock()
        defer { lock.unlock() }
        let info = try infoLocked(code, key)
        guard bytes.count == Int(info.dataSize), bytes.count <= 32 else {
            throw SMCError(kind: .badValue, key: key, code: bytes.count)
        }
        var result: UInt8 = 0
        let status = bytes.withUnsafeBufferPointer { SMCWriteKey(connection, code, info, $0.baseAddress, &result) }
        try check(status, result, key)
    }

    /// Writes a number using the key's own encoding.
    public func write(_ key: String, number: Double) throws {
        let type = Self.name(try info(key).dataType)
        let bytes: [UInt8]
        switch type {
        case "flt ":
            let bits = Float(number).bitPattern
            bytes = [UInt8(bits & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits >> 16 & 0xFF), UInt8(bits >> 24 & 0xFF)]
        case "ui8 ", "flag":
            guard (0...255).contains(number) else { throw SMCError(kind: .badValue, key: key, code: 0) }
            bytes = [UInt8(number)]
        case "fpe2":
            let raw = UInt16(clamping: Int((number * 4).rounded()))
            bytes = [UInt8(raw >> 8), UInt8(raw & 0xFF)]
        default:
            throw SMCError(kind: .badValue, key: key, code: 0)
        }
        try write(key, bytes: bytes)
    }

    // MARK: Private

    private func infoLocked(_ code: UInt32, _ key: String) throws -> SMCKeyInfo {
        if let cached = infoCache[code] {
            return cached
        }
        var info = SMCKeyInfo()
        var result: UInt8 = 0
        let status = SMCGetKeyInfo(connection, code, &info, &result)
        try check(status, result, key)
        infoCache[code] = info
        return info
    }

    private func check(_ status: kern_return_t, _ result: UInt8, _ key: String) throws {
        if status == Self.ioReturnNotPrivileged || status == Self.ioReturnNotPermitted {
            throw SMCError(kind: .notPrivileged, key: key, code: Int(status))
        }
        guard status == KERN_SUCCESS else {
            throw SMCError(kind: .io, key: key, code: Int(status))
        }
        if result == Self.firmwareKeyNotFound {
            throw SMCError(kind: .keyNotFound, key: key, code: Int(result))
        }
        guard result == 0 else {
            throw SMCError(kind: .firmware, key: key, code: Int(result))
        }
    }
}
