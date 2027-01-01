import CryptoKit
import Foundation
import TaptionPlanCore

extension TaptionReadingRowCodec {
    // SQLite 전용. 백업과 충돌 비교용 row(for:)는 기존 표현을 유지한다.
    static func storageRow(for reading: SensorReading, calendar: Calendar) throws -> Row {
        guard let motion = reading.deviceMotion else { return try row(for: reading, calendar: calendar) }
        var base = reading
        base.deviceMotion = nil
        var result = try row(for: base, calendar: calendar)
        let packed = try MotionFields.encode(motion)
        result.extra = "DM1:" + packed + ":" + (result.extra ?? "")
        return result
    }

    enum MotionFields {
        static func encode(_ motion: DeviceMotionSnapshot) throws -> String {
            var flags: UInt8 = 0
            if motion.magneticFieldMicroteslas != nil { flags |= 1 }
            if motion.magneticFieldAccuracy != nil { flags |= 2 }
            if motion.headingDegrees != nil { flags |= 4 }
            var bytes = Data([flags])
            func put(_ value: UInt64) {
                withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
            }
            func number(_ value: Double) throws {
                guard value.isFinite else { throw TaptionStoreV2Error.corruptRow("motion value") }
                put(value.bitPattern)
            }
            func vector(_ value: SensorVector3) throws {
                try number(value.x)
                try number(value.y)
                try number(value.z)
            }
            try vector(motion.gravity)
            try vector(motion.userAcceleration)
            try vector(motion.rotationRate)
            try vector(motion.attitudeRadians)
            if let v = motion.magneticFieldMicroteslas { try vector(v) }
            if let v = motion.magneticFieldAccuracy { put(UInt64(bitPattern: Int64(v))) }
            if let v = motion.headingDegrees { try number(v) }
            let packed = TaptionBackupCodec.lzfse.compress(bytes)
            var packet = Data([packed.codec.rawValue, UInt8(bytes.count)])
            packet.append(contentsOf: SHA256.hash(data: bytes))
            packet.append(packed.data)
            return packet.base64EncodedString()
        }

        static func decode(_ text: Substring) throws -> DeviceMotionSnapshot {
            let error = TaptionStoreV2Error.corruptRow("motion packet")
            guard text.utf8.count <= 256, let packet = Data(base64Encoded: String(text)), packet.count > 34,
                  let codec = TaptionBackupCodec(rawValue: packet[0]), codec == .none || codec == .lzfse else { throw error }
            let bytes = try codec.decompress(Data(packet.dropFirst(34)), expectedSize: Int(packet[1]))
            guard let flags = bytes.first, flags < 8,
                  bytes.count == 97 + (flags & 1 == 0 ? 0 : 24) + (flags & 2 == 0 ? 0 : 8) + (flags & 4 == 0 ? 0 : 8),
                  packet[2..<34].elementsEqual(SHA256.hash(data: bytes)) else { throw error }
            var offset = 1
            func word() -> UInt64 {
                defer { offset += 8 }
                return UInt64(littleEndian: bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) })
            }
            func number() -> Double { Double(bitPattern: word()) }
            func vector() -> SensorVector3 { SensorVector3(x: number(), y: number(), z: number()) }
            return DeviceMotionSnapshot(
                gravity: vector(), userAcceleration: vector(), rotationRate: vector(), attitudeRadians: vector(),
                magneticFieldMicroteslas: flags & 1 == 0 ? nil : vector(),
                magneticFieldAccuracy: flags & 2 == 0 ? nil : Int(Int64(bitPattern: word())),
                headingDegrees: flags & 4 == 0 ? nil : number()
            )
        }
    }
}
