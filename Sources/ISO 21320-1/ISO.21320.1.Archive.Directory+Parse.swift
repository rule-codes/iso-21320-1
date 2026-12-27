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

    // SOURCE: PKWARE APPNOTE 4.3.16, the end record is found before a comment of at most 65,535 bytes.
    static func ends(in tail: [Byte]) -> (exact: Int?, last: Int?) {
        let positions = tail.indices.dropLast(21).suffix(65_536)
        let candidates = positions.reversed().lazy.filter { position in
            Self.integer(in: tail, at: position) as UInt32? == Self.signature.end
        }
        let exact = candidates.first { position in
            let record = tail.dropFirst(position)
            return Self.integer(in: record, at: 20) as UInt16? == UInt16(exactly: record.dropFirst(Length.end).count)
        }
        return (exact, exact ?? candidates.first { _ in true })
    }

    static func whole(_ count: Int) -> Range<Int> { 0..<max(0, count) }

    static func isWhole(_ bytes: ArraySlice<Byte>) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Bool {
        guard let found: UInt32 = integer(in: bytes, at: 0) else { return false }
        guard found == signature.central else {
            throw .signature(expected: signature.central, found: found)
        }
        guard let name: UInt16 = integer(in: bytes, at: 28),
            let extra: UInt16 = integer(in: bytes, at: 30),
            let comment: UInt16 = integer(in: bytes, at: 32)
        else { return false }
        return bytes.count >= Length.central + Int(name) + Int(extra) + Int(comment)
    }

    // SOURCE: PKWARE APPNOTE 4.3.12, the central directory file header, read.
    static func record(
        in bytes: inout ArraySlice<Byte>
    ) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> ISO.`21320`.`1`.Archive.Record {
        let whole = bytes
        let header = whole.span
        let nameLength: UInt16 = try field(in: header, at: 28)
        let extraLength: UInt16 = try field(in: header, at: 30)
        let commentLength: UInt16 = try field(in: header, at: 32)
        let extraStart = Length.central + Int(nameLength)
        let commentStart = extraStart + Int(extraLength)
        let end = commentStart + Int(commentLength)
        guard whole.count >= end else { throw .truncated }
        let name = Array(whole.dropFirst(Length.central).prefix(Int(nameLength)))
        let extra = whole.dropFirst(extraStart).prefix(Int(extraLength))
        let comment = Array(whole.dropFirst(commentStart).prefix(Int(commentLength)))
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
        bytes = whole.dropFirst(end)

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
    static func headerLength(in fixed: ArraySlice<Byte>) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Int {
        let found: UInt32 = try field(in: fixed.span, at: 0)
        guard found == signature.local else { throw .signature(expected: signature.local, found: found) }
        let name: UInt16 = try field(in: fixed.span, at: 26)
        let extra: UInt16 = try field(in: fixed.span, at: 28)
        return Length.local + Int(name) + Int(extra)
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
        integer(in: bytes.span, at: offset)
    }

    static func integer<Integer: FixedWidthInteger>(in bytes: ArraySlice<Byte>, at offset: Int) -> Integer? {
        integer(in: bytes.span, at: offset)
    }

    static func integer<Integer: FixedWidthInteger>(in bytes: Span<Byte>, at offset: Int) -> Integer? {
        guard offset >= 0 else { return nil }
        let field = bytes.extracting(droppingFirst: offset).extracting(first: MemoryLayout<Integer>.size)
        guard field.count == MemoryLayout<Integer>.size else { return nil }
        var value: Integer = 0
        for index in field.indices.reversed() { value = value << 8 | Integer(truncatingIfNeeded: field[index].underlying) }
        return value
    }

    static func field<Integer: FixedWidthInteger>(
        in bytes: ArraySlice<Byte>,
        at offset: Int
    ) throws(ISO.`21320`.`1`.Archive.Directory.Error) -> Integer {
        guard let value: Integer = integer(in: bytes, at: offset) else { throw .truncated }
        return value
    }

    static func field<Integer: FixedWidthInteger>(
        in bytes: Span<Byte>,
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

    static func slice(of bytes: [Byte], in range: Range<Int>) -> ArraySlice<Byte> {
        bytes.dropFirst(max(0, range.lowerBound)).prefix(range.count)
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
