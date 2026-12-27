import Byte

extension ISO.`21320`.`1`.Archive.Directory {

    struct Listing {
        let count: Int
        private(set) var wanted: Range<Int>?
        private(set) var entries: [ISO.`21320`.`1`.Archive.Directory.Entry] = []
        private(set) var comment: [Byte] = []
        private(set) var end = ISO.`21320`.`1`.Archive.End(count: 0, size: 0, offset: 0)
        private var step: Step
        private var records = 0..<0
        private var stated: Stated?
        private var rest: [Byte] = []

        init(count: Int) {
            self.count = count
            self.step = count > Self.short ? .short : .long
            self.wanted = ISO.`21320`.`1`.Archive.Directory.whole(count).suffix(Self.short)
        }
    }
}

extension ISO.`21320`.`1`.Archive.Directory.Listing {

    private typealias Directory = ISO.`21320`.`1`.Archive.Directory

    private enum Step { case short, long, wide, records }

    static var piece: Int { 65_536 }

    // SOURCE: PKWARE APPNOTE 4.3.14 to 4.3.16: 56, 20 and 22 bytes, and a comment of at most 65,535.
    static var short: Int { 98 }
    static var long: Int { 65_577 }

    private var file: Range<Int> { Directory.whole(count) }

    mutating func take(_ bytes: [Byte]) throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        switch step {
        case .short: try takeTail(bytes, isShort: true)
        case .long: try takeTail(bytes, isShort: false)
        case .wide: try takeWide(bytes[...])
        case .records: try takeRecords(bytes)
        }
    }

    // SOURCE: PKWARE APPNOTE 4.3.15 and 4.3.16, the end record and the ZIP64 locator, read.
    private mutating func takeTail(_ tail: [Byte], isShort: Bool) throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        let ends = Directory.ends(in: tail)
        if isShort, ends.exact.map({ $0 < Directory.Length.locator }) ?? true {
            step = .long
            wanted = file.suffix(Self.long)
            return
        }
        guard let position = ends.last else { throw .unterminated }
        let record = tail.dropFirst(position)
        let commentLength: UInt16 = try Directory.field(in: record, at: 20)
        var rest = record.dropFirst(Directory.Length.end)
        comment = Array(try Directory.take(Int(commentLength), from: &rest))
        let disk: UInt16 = try Directory.field(in: record, at: 4)
        let count: UInt16 = try Directory.field(in: record, at: 10)
        let size: UInt32 = try Directory.field(in: record, at: 12)
        let offset: UInt32 = try Directory.field(in: record, at: 16)
        let locator = tail.prefix(position).suffix(Directory.Length.locator)
        let isDeferred = disk == .max || count == .max || size == .max || offset == .max
        guard isDeferred, locator.count == Directory.Length.locator,
            Directory.integer(in: locator, at: 0) as UInt32? == Directory.signature.locator
        else {
            guard disk == 0 else { throw .disks }
            return try open(
                ISO.`21320`.`1`.Archive.End(
                    count: Int(count),
                    size: try Directory.position(size),
                    offset: try Directory.position(offset)
                ),
                before: self.count - tail.count + position
            )
        }
        let disks: UInt32 = try Directory.field(in: locator, at: 16)
        guard disks <= 1 else { throw .disks }
        let start = try Directory.position(try Directory.field(in: locator, at: 8) as UInt64)
        wanted = try Directory.range(at: start, count: Directory.Length.wide, in: file)
        stated = Stated(count: count, size: size, offset: offset, position: start)
        step = .wide
    }

    // SOURCE: PKWARE APPNOTE 4.3.14, the ZIP64 end of central directory record, read.
    private mutating func takeWide(_ record: ArraySlice<Byte>) throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        let found: UInt32 = try Directory.field(in: record, at: 0)
        guard found == Directory.signature.wide else {
            throw .signature(expected: Directory.signature.wide, found: found)
        }
        let end = ISO.`21320`.`1`.Archive.End(
            count: try Directory.position(try Directory.field(in: record, at: 32) as UInt64),
            size: try Directory.position(try Directory.field(in: record, at: 40) as UInt64),
            offset: try Directory.position(try Directory.field(in: record, at: 48) as UInt64)
        )
        try open(end, before: stated?.position ?? count)
        if let stated {
            guard stated.count == .max || Int(stated.count) == end.count,
                stated.size == .max || Int(exactly: stated.size) == end.size,
                stated.offset == .max || Int(exactly: stated.offset) == end.offset
            else { throw .disagreement }
        }
    }

    private mutating func open(
        _ end: ISO.`21320`.`1`.Archive.End,
        before limit: Int
    ) throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        records = try Directory.range(at: end.offset, count: end.size, in: Directory.whole(limit))
        self.end = end
        step = .records
        try want()
    }

    private mutating func want() throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        guard entries.count < end.count else {
            guard records.isEmpty, rest.isEmpty else { throw .surplus }
            wanted = nil
            return
        }
        guard !records.isEmpty else { throw .truncated }
        wanted = records.prefix(Self.piece)
        records = records.dropFirst(Self.piece)
    }

    private mutating func takeRecords(_ bytes: [Byte]) throws(ISO.`21320`.`1`.Archive.Directory.Error) {
        rest.append(contentsOf: bytes)
        var open = rest[...]
        while entries.count < end.count, try Directory.isWhole(open) {
            entries.append(try Directory.entry(in: &open))
        }
        rest = Array(open)
        try want()
    }
}
