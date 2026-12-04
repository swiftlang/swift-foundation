//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if !hasFeature(Embedded)

// The place for which the Hindu calendars compute sunrise, sunset and the local day. Latitude and longitude are in degrees, longitude positive to the east. The offset is the standard offset of the time zone from UTC in hours, without daylight saving time.
internal struct _HinduPlace: Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var standardOffset: Double

    // The traditional meridian of the Hindu calendars, with the offset of India. It is the place when nothing else gives one.
    static let ujjain = _HinduPlace(latitude: 23.15, longitude: 75.7667, standardOffset: 5.5)
}

extension _HinduPlace {
    // The place for a time zone and a locale:
    // 1. the point of the time zone, when the table has one;
    // 2. for a zone without a point (an offset such as GMT+05:30, an alias such as US/Eastern, or a link such as Asia/Kuwait): the first zone of the locale's country with the same standard offset, else the point of the country;
    // 3. for a zone of another country: the point of its continent, the part of the name before "/";
    // 4. else Ujjain.
    init(timeZone: TimeZone, locale: Locale?, at date: Date) {
        let identifier = timeZone.identifier
        let standardSeconds = timeZone.secondsFromGMT(for: date) - Int(timeZone.daylightSavingTimeOffset(for: date))
        let standardOffset = Double(standardSeconds) / 3600
        let hash = Self.hash(identifier.utf8)
        let regionCode = Self.countryCode(locale?.region?.identifier)

        var reader = BitReader()
        var countryPoint: (latitude: Int, longitude: Int)?
        var countryZone: (latitude: Int, longitude: Int)?
        var foundWithoutPoint = false
        for _ in 0..<Self.countryCount {
            let code = reader.read(10)
            let latitude = reader.read(21) - 900_000
            let longitude = reader.read(22) - 1_800_000
            let zoneCount = reader.read(6)
            for _ in 0..<zoneCount {
                let zoneHash = reader.read(24)
                let zoneLatitude = reader.read(14)
                let zoneLongitude = reader.read(16) - 18_000
                let quarters = reader.read(7) - 48
                let hasPoint = zoneLatitude != Self.noPoint
                if zoneHash == hash {
                    if hasPoint {
                        self.init(latitude: Double(zoneLatitude - 5_450) / 100, longitude: Double(zoneLongitude) / 100, standardOffset: standardOffset)
                        return
                    }
                    foundWithoutPoint = true
                }
                if code == regionCode && hasPoint && countryZone == nil && quarters * 900 == standardSeconds {
                    countryZone = (zoneLatitude - 5_450, zoneLongitude)
                }
            }
            if code == regionCode {
                countryPoint = (latitude, longitude)
            }
        }

        let prefix = identifier.utf8.split(separator: UInt8(ascii: "/"), maxSplits: 1, omittingEmptySubsequences: false)
        var continent: (latitude: Int, longitude: Int)?
        if prefix.count == 2 {
            let prefixHash = Self.hash(prefix[0])
            for _ in 0..<reader.read(4) {
                let continentHash = reader.read(24)
                let latitude = reader.read(14) - 5_450
                let longitude = reader.read(16) - 18_000
                if continentHash == prefixHash { continent = (latitude, longitude) }
            }
        }

        if let continent, !foundWithoutPoint {
            self.init(latitude: Double(continent.latitude) / 100, longitude: Double(continent.longitude) / 100, standardOffset: standardOffset)
        } else if let countryZone {
            self.init(latitude: Double(countryZone.latitude) / 100, longitude: Double(countryZone.longitude) / 100, standardOffset: standardOffset)
        } else if let countryPoint {
            self.init(latitude: Double(countryPoint.latitude) / 10_000, longitude: Double(countryPoint.longitude) / 10_000, standardOffset: standardOffset)
        } else {
            self = .ujjain
        }
    }

    // A 24 bit hash of a time zone name: FNV-1a over the UTF-8 bytes, folded from 32 bits.
    private static func hash<Bytes: Sequence<UInt8>>(_ bytes: Bytes) -> Int {
        var value: UInt32 = 0x811C9DC5
        for byte in bytes {
            value = (value ^ UInt32(byte)) &* 0x01000193
        }
        return Int((value >> 24) ^ (value & 0xFFFFFF))
    }

    // A two letter region as a number from 0 to 675, or -1.
    private static func countryCode(_ region: String?) -> Int {
        guard let region, region.utf8.count == 2 else { return -1 }
        let letters = Array(region.utf8)
        guard (65...90).contains(letters[0]), (65...90).contains(letters[1]) else { return -1 }
        return Int(letters[0] - 65) * 26 + Int(letters[1] - 65)
    }

    private struct BitReader {
        var offset = 0

        mutating func read(_ width: Int) -> Int {
            let word = offset >> 6, shift = offset & 63
            var value = _HinduPlace.bits[word] >> UInt64(shift)
            if shift + width > 64 { value |= _HinduPlace.bits[word + 1] << UInt64(64 - shift) }
            offset += width
            return Int(value & ((1 << UInt64(width)) - 1))
        }
    }

    private static let countryCount = 35
    private static let noPoint = (1 << 14) - 1

    // The places of the countries where the Hindu calendars are used, and of their large communities abroad, packed with the low bits first.
    // For each of the 35 countries: the code (10 bits, the last country with code 1023 holds time zone aliases of other countries), latitude and longitude × 10,000 plus 900,000 and 1,800,000 (21 and 22 bits), the number of zones (6 bits).
    // Then for each zone, in order of population: the hash of its name (24 bits), latitude × 100 plus 5,450 (14 bits, all ones for a zone without a point), longitude × 100 plus 18,000 (16 bits), the standard offset in quarter hours plus 48 (7 bits).
    // At the end the number of continents (4 bits) and for each one the hash of its name, latitude and longitude as for a zone (24, 14 and 16 bits).
    private static let bits: [UInt64] = [
        0x3031E16145DD2004, 0x1480B7D4F9617B05, 0x3BB9991C48A16574, 0xEA4FB508E847BE23,
        0xDA03562119C00018, 0x490A96C3FEE0914F, 0xEAD3C6D87EF11A13, 0xFD4EF74B102C4407,
        0x1FA01D6959F6448C, 0x57D0190B6C410B95, 0x3D3385F7CD880843, 0xD06BF252B9ACF8E4,
        0x8919E33087359E5A, 0xA7239949EB9E839C, 0x50B2A2B3A00ED378, 0x69A27A386052641A,
        0x18CBCA23775410C8, 0xBC0000FFFC3B4CA8, 0xA01A4938E3D90A16, 0x1A4869558014ACFB,
        0xA01143FA9329536C, 0xF7262231B89F7CB3, 0x8AC5D405AF135DBE, 0x88D68480BB967569,
        0xD4F1971016814E99, 0xBEAD49B202EB6A87, 0x2FE41E72384E9D32, 0x18CED52B470AE46E,
        0xC9E30A151CC102ED, 0x16EA448B14182145, 0xBE8FAAFB1673044B, 0x18D1DD4CD1EA6075,
        0x9FDA8D7AA00E4C0E, 0x3A8F824C34B15181, 0x04852FFD6D07A228, 0xA0BACD6274F38C65,
        0x141662B10B568548, 0x628231F681096A17, 0x6E503F6AE519E3C0, 0x148A0B1C51134DF8,
        0xCED413B06335BF5C, 0x17395A25C4D398B1, 0xDF045B44B89A7310, 0x64B09A01DAC67D5E,
        0xA5FEC49E08C0238D, 0x187E9FF8816F4C02, 0x5EB2F5A4EB44739A, 0x3A5A6B661D056DC9,
        0x874B4FE47B2B0464, 0x90E969803FF0608C, 0x321D2D3F522F2C11, 0x4643A5A5B95AF582,
        0x14A5E3DD8ADA5A30, 0xA02F975FCBBA0D28, 0xAC19C1B8E287D86E, 0x71C668D5785EFE81,
        0x5C5C1757B2E84046, 0xFE84344B3096A38B, 0x2825BC184559DB12, 0x6DC28D3C54B25328,
        0xFDB456C818B259E4, 0x9D94CE943C0000FF, 0x5FFCE1B07019E993, 0x94617DD4A2466581,
        0xE16F617C16E41A88, 0x0F5355501AA64A6B, 0x5CC635A66CB43819, 0x1ABED85C6CA8A840,
        0xD0716957956DC244, 0xAC170D906B72F8AE, 0xB0B40000FFFC7DE5, 0xDB701A1F05A3EB72,
        0xBCB5C767A480781B, 0x7829241D889B0EDD, 0xAC16BC608A951B8C, 0xFF12E808191A00A2,
        0xA5C056C8400000FF, 0x7C07263E6019A748, 0xFB632DD6D0446081, 0x717CAB6D117018D4,
        0xFB521517D2DF3C5A, 0x0000FFFE22FB1C18, 0x18A5F6230032EA40, 0x3C58907BA7F1B214,
        0xA01AD3F95BDC02ED, 0xF2D06EE157296AC9, 0xD99014C3131D4190, 0x8D00A430C35E466F,
        0x61D49C1485109EB8, 0x950D03A00000FFFC, 0xFE9563B8183AD4D9, 0x9B8FF7073C0000FF,
        0xFFFC20FF80181BFF, 0x812755EF0D3C0000, 0x6794C659016E13ED, 0x2CF298A86C1D1C29,
        0x2299D9D6C8669385, 0x0EA749A06DE71620, 0x018208A5CB69E68A, 0x384BBF2E9856E349,
        0x070934243BFA3234, 0x30E1295C75A1DB2D, 0x4D9C24A8934D6C4E, 0x7E238483F23339F3,
        0x2C7A7091F25536CB, 0xC32F0E124B48911A, 0xD3A009C2438914DC, 0x5363E2384A2B236C,
        0xB9A49FA60904E5A3, 0xB1E924B4C1236483, 0x74C9CB7B98247A95, 0x7B292C2C330482F3,
        0xCF2CB59BDE607AFA, 0xE9F03E9D778C0F59, 0x9D26835B09A181E8, 0x3B2653E44D9E283A,
        0xD44C4B62F7E18506, 0x18208A5CE1F134A0, 0x8178569A4459B390, 0x30473AC104685D21,
        0x8608BB5740DEF4CA, 0x18C12EAAB4C7688D, 0xA1181F77646A47BF, 0x10C3016CEE7C3D0E,
        0x91C0400A7531C6FF, 0xCD450808A67676CB, 0x55F9801791BA111C, 0x7741FFB851402C26,
        0x7CB7A34026DDD01B, 0x9BC0274D384F9490, 0xDE6DDB328A8F9CD1, 0x86C99F8143939E97,
        0x91E6077DC6F9E24B, 0x0C3A98840AEC3139, 0x310EDEAA0B86E986, 0x290D9744C2CA34B7,
        0x458986B6917ED116, 0x00000000000088B8,
    ]
}

#endif
