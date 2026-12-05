import Foundation

/// Only the two-byte dashboard reads shared by the Ninebot E-series command table
/// and NinebotPlay's telemetry. Compatibility with MZ MIX is checked by reply.
enum DashboardRegister: UInt8, CaseIterable {
    case voltage = 0xB1
    case charge = 0xB5
    case motorPower = 0xBD

    static let board: UInt8 = 0x01
    var field: DialField {
        switch self {
        case .voltage: return .voltage
        case .charge: return .vehicleBattery
        case .motorPower: return .power
        }
    }

    func reading(from frame: VehicleBLEFrame) -> Double? {
        guard frame.src == Self.board, frame.dst == 0x3E, frame.command == 0x04,
              frame.index == rawValue, frame.payload.count == 2 else { return nil }
        let bytes = Array(frame.payload)
        let word = UInt16(bytes[0]) | UInt16(bytes[1]) << 8
        switch self {
        case .voltage: return (1000...15000).contains(word) ? Double(word) / 100 : nil
        case .charge: return word <= 100 ? Double(word) : nil
        case .motorPower: return word == UInt16.max || word == 0x8000 ? nil : Double(Int16(bitPattern: word))
        }
    }
}
