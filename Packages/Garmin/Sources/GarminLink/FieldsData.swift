// Goes when the settings branch is merged: its `Fields` has both.
package extension Fields {
    func data(_ number: Int) -> [UInt8]? {
        guard case .bytes(let bytes)? = all.last(where: { $0.number == number })?.value else { return nil }
        return Array(bytes)
    }

    func with(_ number: Int, data: [UInt8]) -> Fields {
        var raw: [UInt8] = []
        for var part in [UInt64(number) << 3 | 2, UInt64(data.count)] {
            while part >= 0x80 {
                raw.append(UInt8(truncatingIfNeeded: part) | 0x80)
                part >>= 7
            }
            raw.append(UInt8(part))
        }
        return Fields((bytes + raw + data)[...]) ?? self
    }
}
