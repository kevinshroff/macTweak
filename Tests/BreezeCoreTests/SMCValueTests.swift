@testable import BreezeCore
import XCTest

final class SMCValueTests: XCTestCase {
    func testDecodesLittleEndianFloat() {
        let bits = Float(1499).bitPattern
        let bytes = [UInt8(bits & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits >> 16 & 0xFF), UInt8(bits >> 24 & 0xFF)]
        XCTAssertEqual(SMCValue(key: "F0Mn", type: "flt ", bytes: bytes).doubleValue, 1499)
    }

    func testDecodesIntegerAndFixedPointTypes() {
        XCTAssertEqual(SMCValue(key: "FNum", type: "ui8 ", bytes: [2]).doubleValue, 2)
        XCTAssertEqual(SMCValue(key: "X", type: "ui16", bytes: [0x01, 0x02]).doubleValue, 258)
        XCTAssertEqual(SMCValue(key: "#KEY", type: "ui32", bytes: [0, 0, 0x08, 0x3E]).doubleValue, 2110)
        XCTAssertEqual(SMCValue(key: "TC0P", type: "sp78", bytes: [0x2A, 0x80]).doubleValue, 42.5)
        XCTAssertEqual(SMCValue(key: "F0Ac", type: "fpe2", bytes: [0x17, 0x70]).doubleValue, 1500)
    }

    func testRejectsMalformedValues() {
        XCTAssertNil(SMCValue(key: "F0Ac", type: "flt ", bytes: [0, 0]).doubleValue)
        XCTAssertNil(SMCValue(key: "X", type: "ch8*", bytes: [65]).doubleValue)
    }

    func testFourCharacterCodesRoundTrip() {
        XCTAssertEqual(SMC.code("F0Md"), 0x4630_4D64)
        XCTAssertEqual(SMC.name(SMC.code("Tp0T")), "Tp0T")
    }

    func testChipFamilyFromBrand() {
        XCTAssertEqual(ChipInfo.family(forBrand: "Apple M1 Max"), .m1)
        XCTAssertEqual(ChipInfo.family(forBrand: "Apple M2"), .m2)
        XCTAssertEqual(ChipInfo.family(forBrand: "Apple M3 Pro"), .m3)
        XCTAssertEqual(ChipInfo.family(forBrand: "Apple M4 Max"), .m4)
        XCTAssertEqual(ChipInfo.family(forBrand: "Apple M5"), .unknown)
    }
}
