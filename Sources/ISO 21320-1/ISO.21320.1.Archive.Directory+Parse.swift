import Binary
import Byte
import Time

extension ISO.`21320`.`1`.Archive.Directory {

    // SOURCE: PKWARE APPNOTE 4.3, the signature of each record.
    static let signature = (
        central: UInt32(0x0201_4B50),
        local: UInt32(0x0403_4B50),
        end: UInt32(0x0605_4B50),
        wide: UInt32(0x0606_4B50),
        locator: UInt32(0x0706_4B50),
        descriptor: UInt32(0x0807_4B50)
    )

    static let length = (end: 22, central: 46, local: 30, wide: 56, locator: 20)

    // SOURCE: PKWARE APPNOTE 4.3.16, the end record is found before a comment of at most 65,535 bytes.
    static func ends(in tail: [Byte]) -> (exact: Int?, last: Int?) {
        let positions = tail.indices.dropLast(21).suffix(1 << 16)
        let candidates = positions.reversed().lazy.filter { position in
            Self.integer(in: tail, at: position) as UInt32? == Self.signature.end
        }
        let exact = candidates.first { position in
            let record = tail.dropFirst(position)
            return Self.integer(in: record, at: 20) as UInt16? == UInt16(exactly: record.dropFirst(length.end).count)
        }
        return (exact, exact ?? candidates.first { _ in true })
    }

    static func isWhole(_ bytes: ArraySlice<Byte>) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Bool {
        guard let found: UInt32 = integer(in: bytes, at: 0) else { return false }
        guard found == signature.central else {
            throw .signature(expected: signature.central, found: found)
        }
        guard let name: UInt16 = integer(in: bytes, at: 28),
            let extra: UInt16 = integer(in: bytes, at: 30),
            let comment: UInt16 = integer(in: bytes, at: 32)
        else { return false }
        var rest = bytes
        return [length.central, Int(name), Int(extra), Int(comment)].allSatisfy { taken($0, from: &rest) != nil }
    }

    // SOURCE: PKWARE APPNOTE 4.3.12, the central directory file header, read.
    static func record(
        in bytes: inout ArraySlice<Byte>
    ) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> ISO.`21320`.`1`.Archive.Record {
        let header = bytes
        let found: UInt32 = try field(in: header, at: 0)
        guard found == signature.central else {
            throw .signature(expected: signature.central, found: found)
        }
        let nameLength: UInt16 = try field(in: header, at: 28)
        let extraLength: UInt16 = try field(in: header, at: 30)
        let commentLength: UInt16 = try field(in: header, at: 32)
        var rest = header
        _ = try take(length.central, from: &rest)
        let name = Array(try take(Int(nameLength), from: &rest))
        let extra = try take(Int(extraLength), from: &rest)
        let comment = Array(try take(Int(commentLength), from: &rest))
        let path = ISO.`21320`.`1`.Name(try text(name))
        var fields = try Self.fields(extra, path: path)

        let compressed: UInt32 = try field(in: header, at: 20)
        let size: UInt32 = try field(in: header, at: 24)
        let offset: UInt32 = try field(in: header, at: 42)
        var wide = ArraySlice(fields.first { $0.identifier == ISO.`21320`.`1`.Field.zip64 }?.bytes ?? [])
        let sizes = (
            size: try widened(size, from: &wide),
            compressed: try widened(compressed, from: &wide),
            offset: try widened(offset, from: &wide)
        )
        var modified: Int32?
        if let stamp = fields.first(where: { $0.identifier == ISO.`21320`.`1`.Field.timestamp }),
            stamp.bytes.count >= 5, let flags = stamp.bytes.first, flags.underlying & 1 != 0
        {
            modified = integer(in: stamp.bytes, at: 1)
        }
        fields.removeAll { field in
            field.identifier == ISO.`21320`.`1`.Field.zip64 || field.identifier == ISO.`21320`.`1`.Field.timestamp
        }
        bytes = rest

        return ISO.`21320`.`1`.Archive.Record(
            made: try field(in: header, at: 4),
            flags: try field(in: header, at: 8),
            method: try field(in: header, at: 10),
            time: try field(in: header, at: 12),
            date: try field(in: header, at: 14),
            checksum: try field(in: header, at: 16),
            compressed: sizes.compressed,
            size: sizes.size,
            offset: sizes.offset,
            hints: try field(in: header, at: 36),
            attributes: try field(in: header, at: 38),
            name: name,
            comment: comment,
            modified: modified,
            fields: fields
        )
    }

    // SOURCE: PKWARE APPNOTE 4.3.7, the length of a local file header.
    static func headerLength(in fixed: [Byte]) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Int {
        let found: UInt32 = try field(in: fixed[...], at: 0)
        guard found == signature.local else { throw .signature(expected: signature.local, found: found) }
        let name: UInt16 = try field(in: fixed[...], at: 26)
        let extra: UInt16 = try field(in: fixed[...], at: 28)
        return 30 + Int(name) + Int(extra)
    }

    // SOURCE: PKWARE APPNOTE 4.5.1, each extra field is an identifier, a size and that many bytes.
    static func fields(
        _ extra: ArraySlice<Byte>,
        path: ISO.`21320`.`1`.Name
    ) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> [ISO.`21320`.`1`.Field] {
        var fields: [ISO.`21320`.`1`.Field] = []
        var rest = extra
        while let identifier: UInt16 = integer(in: rest, at: 0), let count: UInt16 = integer(in: rest, at: 2) {
            rest = rest.dropFirst(4)
            guard let bytes = taken(Int(count), from: &rest) else { throw .extra(path: path) }
            fields.append(ISO.`21320`.`1`.Field(identifier: identifier, bytes: Array(bytes)))
        }
        return fields
    }

    // SOURCE: PKWARE APPNOTE 4.5.3, the ZIP64 values stand in order, only for fields that defer.
    static func widened(_ value: UInt32, from wide: inout ArraySlice<Byte>) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Int {
        guard value == .max else { return try position(value) }
        guard wide.count >= 8, let number = UInt64(bytes: wide.prefix(8)) else { throw .zip64 }
        wide = wide.dropFirst(8)
        return try position(number)
    }

    static func integer<Integer: FixedWidthInteger>(in bytes: [Byte], at offset: Int) -> Integer? {
        integer(in: bytes[...], at: offset)
    }

    static func integer<Integer: FixedWidthInteger>(in bytes: ArraySlice<Byte>, at offset: Int) -> Integer? {
        guard offset >= 0 else { return nil }
        let field = bytes.dropFirst(offset).prefix(MemoryLayout<Integer>.size)
        return field.count == MemoryLayout<Integer>.size ? Integer(bytes: field) : nil
    }

    static func field<Integer: FixedWidthInteger>(
        in bytes: ArraySlice<Byte>,
        at offset: Int
    ) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Integer {
        guard let value: Integer = integer(in: bytes, at: offset) else { throw .truncated }
        return value
    }

    static func taken(_ count: Int, from bytes: inout ArraySlice<Byte>) -> ArraySlice<Byte>? {
        let taken = bytes.prefix(max(0, count))
        guard taken.count == count else { return nil }
        bytes = bytes.dropFirst(taken.count)
        return taken
    }

    static func take(_ count: Int, from bytes: inout ArraySlice<Byte>) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> ArraySlice<Byte> {
        guard let taken = taken(count, from: &bytes) else { throw .truncated }
        return taken
    }

    static func range(at start: Int, count: Int, in whole: Range<Int>) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Range<Int> {
        let range = whole.dropFirst(max(0, start)).prefix(max(0, count))
        guard start <= whole.count, range.count == count else { throw .truncated }
        return range
    }

    static func slice(of bytes: [Byte], in range: Range<Int>) -> [Byte] {
        Array(bytes.dropFirst(max(0, range.lowerBound)).prefix(range.count))
    }

    // SOURCE: PKWARE APPNOTE appendix D departed from: unflagged names are read as UTF-8, not code page 437.
    static func text(_ bytes: [Byte]) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> String {
        guard let text = String(validating: bytes.lazy.map(\.underlying), as: UTF8.self) else {
            throw .name(bytes)
        }
        return text
    }

    static func position(_ value: some BinaryInteger) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Int {
        guard let position = Int(exactly: value) else { throw .truncated }
        return position
    }
}
