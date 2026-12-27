import Byte
import Cardinal
import Stream
import Testing

@testable import ISO_21320_1

@Suite(.timeLimit(.minutes(1)))
struct `ISO.21320.1.Archive Damage Tests` {
    typealias Archive = ISO.`21320`.`1`.Archive

    private static let local = 0
    private static let central = 32
    private static let end = 79

    private static func one() throws -> [Byte] {
        var archive = Archive()
        try archive.add(path: "a", content: "x", compression: .disabled)
        return archive.finalize().map(Byte.init(bitPattern:))
    }

    private static func patched(_ bytes: [Byte], _ changes: [Int: [UInt8]]) -> [Byte] {
        var bytes = bytes
        for (start, values) in changes {
            for (offset, value) in values.enumerated() { bytes[start + offset] = Byte(bitPattern: value) }
        }
        return bytes
    }

    private static func check(_ bytes: [Byte], fails error: Archive.Directory.Error) async throws {
        #expect(throws: error) {
            let directory = try Archive.Directory(bytes)
            for entry in directory.entries { _ = try directory.read(entry) }
        }
        await #expect(throws: Archive.Failure<Fault, Never>.directory(error)) {
            let source = try await `ISO.21320.1.Archive Pieces Tests`.source(bytes)
            for entry in source.entries { _ = try await `ISO.21320.1.Archive Pieces Tests`.contents(source.read(entry)) }
        }
    }

    static let damages: [([Int: [UInt8]], Archive.Directory.Error)] = [
        ([central: [0]], .signature(expected: 0x0201_4B50, found: 0x0201_4B00)),
        ([local: [0]], .signature(expected: 0x0403_4B50, found: 0x0403_4B00)),
        ([central + 8: [1]], .encrypted(path: "a")),
        ([central + 10: [99]], .compression(path: "a", method: 99)),
        ([central + 24: [255, 255, 255, 255]], .zip64),
        ([central + 42: [200]], .truncated),
        ([central + 42: [80]], .truncated),
        ([central + 20: [90], local + 18: [90]], .truncated),
        ([central + 28: [200]], .truncated),
        ([central + 24: [2], local + 22: [2]], .size(expected: 2, found: 1)),
        ([central + 24: [0], local + 22: [0]], .size(expected: 0, found: 1)),
        ([central + 10: [8], local + 8: [8]], .deflate(.unexpectedEndOfInput)),
        ([end + 4: [1]], .disks),
        ([end + 10: [2]], .truncated),
        ([end + 12: [90]], .truncated),
        ([end + 16: [200]], .truncated),
        ([end: [0]], .unterminated),
        ([end + 20: [1]], .truncated),
    ]

    @Test(arguments: damages.indices)
    func `a damaged number is a typed error, whole and in pieces`(index: Int) async throws {
        let (changes, error) = Self.damages[index]

        try await Self.check(Self.patched(try Self.one(), changes), fails: error)
    }

    @Test(
        arguments: [
            ([(0x0606_4B50, 0, [0])], Archive.Directory.Error.signature(expected: 0x0606_4B50, found: 0x0606_4B00)),
            ([(0x0706_4B50, 16, [2])], .disks),
            ([(0x0706_4B50, 8, [255, 255])], .truncated),
            ([(0x0706_4B50, 8, [0, 0, 0, 0, 0, 0, 0, 128])], .truncated),
            ([(0x0606_4B50, 48, [0, 0, 0, 0, 0, 0, 0, 255])], .truncated),
            ([(0x0606_4B50, 40, [255, 255])], .truncated),
        ] as [([(UInt32, Int, [UInt8])], Archive.Directory.Error)]
    )
    func `a damaged 64-bit end record is a typed error`(changes: [(UInt32, Int, [UInt8])], error: Archive.Directory.Error) async throws {
        let wide = `ISO.21320.1.Fixtures`.stream
        var patches: [Int: [UInt8]] = [:]
        for (signature, offset, values) in changes {
            let start = try #require(wide.indices.last { Archive.Directory.integer(in: wide, at: $0) as UInt32? == signature })
            patches[start + offset] = values
        }
        let end = try #require(Archive.Directory.ends(in: wide).last)
        patches[end + 10] = [255, 255]

        try await Self.check(Self.patched(wide, patches), fails: error)
    }

    @Test
    func `a directory with bytes after its last entry is read, and one with a cut extra field is not`() async throws {
        let field = ISO.`21320`.`1`.Field(identifier: 0x7777, bytes: [1, 2].map(Byte.init(bitPattern:)))
        var archive = Archive()
        try archive.add(
            path: "a",
            data: [],
            metadata: .init(timestamp: ISO.`21320`.`1`.Timestamp(date: 0x0021, time: 0), fields: [field])
        )
        let bytes = archive.finalize().map(Byte.init(bitPattern:))
        let central = try `ISO.21320.1.Entry Metadata Tests`.end(of: bytes).offset

        #expect(try Archive.Directory(bytes).entries.first?.fields == [field])
        try await Self.check(Self.patched(bytes, [central + 49: [3]]), fails: .extra(path: "a"))
    }

    @Test
    func `a deflated entry that is cut or continues wrongly is a typed error`() async throws {
        var archive = Archive()
        try archive.add(path: "a", content: String(repeating: "abc", count: 100))
        let bytes = archive.finalize().map(Byte.init(bitPattern:))
        let whole = try Archive.Directory(bytes)
        let entry = try #require(whole.entries.first)
        let central = try `ISO.21320.1.Entry Metadata Tests`.end(of: bytes).offset
        let cut = UInt8(entry.compressedSize - 1)

        try await Self.check(Self.patched(bytes, [18: [cut], central + 20: [cut]]), fails: .deflate(.unexpectedEndOfInput))
    }

    @Test
    func `a mode is read from Unix and macOS hosts alone, and a folder is known without one`() throws {
        let directory = { (made: UInt8, attributes: [UInt8]) in
            try Archive.Directory(Self.patched(try Self.one(), [Self.central + 5: [made], Self.central + 38: attributes]))
        }
        let modes = try [UInt8(3), 19, 0].map { try directory($0, [0, 0, 0xA4, 0x81]).entries.first?.mode?.permissions }

        #expect(modes == [0o644, 0o644, nil])
        #expect(try directory(0, [0x10, 0, 0, 0]).entries.first?.kind == .directory)
        #expect(try directory(0, [0, 0, 0, 0]).entries.first?.kind == .file)
        #expect(try directory(3, [0, 0, 0, 0]).entries.first?.mode == nil)
    }

    @Test
    func `what an archive cannot hold is refused when it is added`() async throws {
        let timestamp = try ISO.`21320`.`1`.Timestamp(date: 0x0021, time: 0)
        let metadata = { (comment: Int, field: Int) in
            ISO.`21320`.`1`.Metadata(
                timestamp: timestamp,
                comment: String(repeating: "c", count: comment),
                fields: [.init(identifier: 0x7777, bytes: [Byte](repeating: Byte(bitPattern: 0), count: field))]
            )
        }
        var archive = Archive()

        #expect(throws: Archive.Error.comment(length: 65_536)) { try archive.add(path: "a", data: [], metadata: metadata(65_536, 0)) }
        #expect(throws: Archive.Error.fields(length: 65_536)) { try archive.add(path: "a", data: [], metadata: metadata(0, 65_504)) }
        try archive.add(path: "a", data: [], metadata: metadata(65_535, 65_503))
        let directory = try Archive.Directory(archive.finalize().map(Byte.init(bitPattern:)))
        let entry = try #require(directory.entries.first)
        #expect(try entry.metadata == metadata(65_535, 65_503))
        #expect(entry.mode == nil)

        var writer = Archive.Writer(Appended(trace: Trace()))
        var reader = Pieces(rest: [], piece: 1)
        await #expect(throws: Archive.Failure<Fault, Fault>.archive(.comment(length: 65_536))) {
            try await writer.add(path: "a", from: &reader, metadata: metadata(65_536, 0))
        }
    }

    @Test
    func `an entry whose extra fields leave no room for 64-bit sizes is not copied`() async throws {
        var record = Archive.Record(
            made: 0x031E,
            flags: 0,
            method: 0,
            time: 0,
            date: 0x0021,
            checksum: 0,
            compressed: 0,
            size: 0,
            offset: 0,
            hints: 0,
            attributes: 0,
            name: [Byte(bitPattern: 0x61)],
            comment: [],
            modified: nil,
            fields: [.init(identifier: 0x7777, bytes: [Byte](repeating: Byte(bitPattern: 0), count: 65_520))]
        )
        var output: [UInt8] = []
        record.writeLocal(fields: [], to: &output)
        let start = output.count
        record.offset = 0
        record.writeCentral(to: &output)
        Archive.End(count: 1, size: output.count - start, offset: start).write(comment: [], to: &output)
        let bytes = output.map(Byte.init(bitPattern:))
        let directory = try Archive.Directory(bytes)
        let entry = try #require(directory.entries.first)
        var archive = Archive()
        var writer = Archive.Writer(Appended(trace: Trace()))
        let source = try await `ISO.21320.1.Archive Pieces Tests`.source(bytes)

        #expect(throws: Archive.Failure<Never, Never>.archive(.fields(length: 65_552))) { try archive.copy(entry, from: directory) }
        await #expect(throws: Archive.Failure<Fault, Fault>.archive(.fields(length: 65_552))) {
            try await writer.copy(entry, from: source)
        }
    }

    @Test
    func `a source that fails in the data of an entry stops its copy`() async throws {
        let bytes = try Self.one()
        let source = try await Archive.Source(count: Cardinal(UInt(bytes.count))) { position, output throws(Fault) in
            guard position != 31 else { throw .refused }
            for byte in bytes.dropFirst(position).prefix(output.freeCapacity) { output.append(byte) }
        }
        var writer = Archive.Writer(Appended(trace: Trace()))

        await #expect(throws: Archive.Failure<Fault, Fault>.source(.refused)) { try await writer.copy(source.entries[0], from: source) }
    }

    @Test
    func `a destination that refuses a piece of the directory stops the archive`() async throws {
        var writer = Archive.Writer(Appended(trace: Trace(), allowed: 2000))
        for number in 0..<2000 { try await writer.add(path: ISO.`21320`.`1`.Name("folder/\(number).txt"), data: []) }
        do throws(Archive.Failure<Never, Fault>) {
            try await writer.finish()
            Issue.record("the archive was finished")
        } catch {
            #expect(error == .destination(.refused))
        }
    }

    @Test
    func `a failure keeps its cause when its destination widens`() {
        typealias Narrow = Archive.Failure<Fault, Never>
        let causes: [(Narrow, Archive.Failure<Fault, Fault>)] = [
            (.source(.refused), .source(.refused)), (.directory(.disks), .directory(.disks)), (.archive(.signature), .archive(.signature)),
        ]

        #expect(causes.allSatisfy { $0.widened() == $1 })
    }

    @Test(
        arguments: [
            (0, 0x0021, 0), (315_532_800, 0x0021, 0), (315_532_803, 0x0021, 1), (4_354_819_198, 0xFF9F, 0xBF7D),
            (.max, 0xFF9F, 0xBF7D), (.min, 0x0021, 0),
        ] as [(Int64, UInt16, UInt16)]
    )
    func `the nearest MS-DOS time of an instant is even and inside its years`(seconds: Int64, date: UInt16, time: UInt16) {
        let timestamp = ISO.`21320`.`1`.Timestamp(nearest: seconds)

        #expect(timestamp.date == date)
        #expect(timestamp.time == time)
    }

    @Test
    func `the four kinds of a mode keep their bits`() {
        let kinds: [ISO.`21320`.`1`.Mode.Kind] = [.file, .directory, .symbolicLink, .other(0o010000)]

        #expect(kinds.map { ISO.`21320`.`1`.Mode(kind: $0, permissions: 0o17777).rawValue } == [0o107777, 0o047777, 0o127777, 0o017777])
        #expect(kinds.map { ISO.`21320`.`1`.Mode(kind: $0, permissions: 0).kind } == kinds)
        #expect(ISO.`21320`.`1`.Mode(rawValue: 0o644).kind == nil)
    }

    private static func record(
        _ name: String,
        _ data: [UInt8],
        method: UInt16 = 0,
        fields: [ISO.`21320`.`1`.Field] = [],
        attributes: UInt32 = 0
    ) throws -> Archive.Record {
        var archive = Archive()
        try archive.add(path: "x", content: "x", compression: .disabled)
        let checksum = try #require(Archive.Directory(archive.finalize().map(Byte.init(bitPattern:))).entries.first).checksum
        return Archive.Record(
            made: 0x031E,
            flags: 0,
            method: method,
            time: 0,
            date: 0x0021,
            checksum: checksum,
            compressed: data.count,
            size: 1,
            offset: 0,
            hints: 0,
            attributes: attributes,
            name: name.utf8.map(Byte.init(bitPattern:)),
            comment: [],
            modified: nil,
            fields: fields
        )
    }

    @Test
    func `a deflate stream without its last block is refused when everything else is right`() async throws {
        let data: [UInt8] = [0, 1, 0, 0xFE, 0xFF, 0x78]
        let record = try Self.record("a", data, method: 8)
        var output: [UInt8] = []
        record.writeLocal(fields: [], to: &output)
        output += data
        let start = output.count
        record.writeCentral(to: &output)
        Archive.End(count: 1, size: output.count - start, offset: start).write(comment: [], to: &output)

        try await Self.check(output.map(Byte.init(bitPattern:)), fails: .deflate(.unexpectedEndOfInput))
    }

    @Test
    func `a copied entry keeps the fields of its local header and states 64-bit sizes once`() throws {
        let own = ISO.`21320`.`1`.Field(identifier: 0x7777, bytes: [1, 2, 3].map(Byte.init(bitPattern:)))
        var record = try Self.record("a", [0x78])
        record.flags = Archive.Record.deferred
        var output: [UInt8] = []
        record.writeLocal(fields: [own], to: &output)
        output.append(0x78)
        let start = output.count
        record.writeCentral(to: &output)
        Archive.End(count: 1, size: output.count - start, offset: start).write(comment: [], to: &output)
        let bytes = output.map(Byte.init(bitPattern:))
        let directory = try Archive.Directory(bytes)
        var archive = Archive()
        try archive.copy(directory.entries[0], from: directory)
        let copied = archive.finalize().map(Byte.init(bitPattern:))
        let length: UInt16 = try #require(Archive.Directory.integer(in: copied, at: 28))

        #expect(length == 7)
        #expect(try Archive.Directory(copied).read(Archive.Directory(copied).entries[0]).map(\.underlying) == [0x78])
    }

    @Test
    func `a number is read inside the bytes alone`() {
        let bytes = [1, 2, 3].map(Byte.init(bitPattern:))

        #expect([-1, 0, 1, 2, .max].map { Archive.Directory.integer(in: bytes, at: $0) as UInt16? } == [nil, 0x0201, 0x0302, nil, nil])
    }
}
