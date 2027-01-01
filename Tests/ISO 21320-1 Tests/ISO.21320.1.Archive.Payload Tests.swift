import Byte
import Cardinal
import ISO_21320_1
import Standard_Library_Extensions_Test_Support
import Stream
import Testing

@Suite(.hang)
struct `ISO.21320.1.Archive.Payload Tests` {
    typealias Archive = ISO.`21320`.`1`.Archive
    typealias Payload = Archive.Payload
    typealias Mode = ISO.`21320`.`1`.Mode

    struct Item {
        let path: ISO.`21320`.`1`.Name
        let content: [Byte]
        let mode: Mode
    }

    static func bytes(_ text: String) -> [Byte] {
        text.utf8.map(Byte.init(bitPattern:))
    }

    static let text = bytes(String(repeating: "deflate me ", count: 2_000))

    static let items = [
        Item(path: "plain.txt", content: bytes("x"), mode: Mode(kind: .file, permissions: 0o644)),
        Item(path: "bin/run.sh", content: text, mode: Mode(kind: .file, permissions: 0o755)),
        Item(path: "link", content: bytes("bin/run.sh"), mode: Mode(kind: .symbolicLink, permissions: 0o777)),
        Item(path: "empty", content: [], mode: Mode(kind: .file, permissions: 0o600)),
        Item(path: "Grüße.txt", content: text, mode: Mode(kind: .file, permissions: 0o644)),
    ]

    static var compressed: [(Item, Payload)] {
        items.map { ($0, Payload(compressing: $0.content)) }
    }

    static func metadata(_ mode: Mode) throws -> ISO.`21320`.`1`.Metadata {
        ISO.`21320`.`1`.Metadata(timestamp: try ISO.`21320`.`1`.Timestamp(date: 0x5865, time: 0x6CB5), mode: mode)
    }

    static func streamed(_ entries: [(Item, Payload)]) async throws -> [Byte] {
        let trace = Trace()
        var writer = Archive.Writer(Appended(trace: trace))
        for (item, payload) in entries {
            try await writer.add(path: item.path, payload: payload, metadata: try metadata(item.mode))
        }
        try await writer.finish()
        return trace.bytes
    }

    static func held(_ entries: [(Item, Payload)]) throws -> [Byte] {
        var archive = Archive()
        for (item, payload) in entries {
            try archive.add(path: item.path, payload: payload, metadata: try metadata(item.mode))
        }
        return archive.finalize().map(Byte.init(bitPattern:))
    }

    @Test func `compressing keeps the smaller form and states the content`() {
        let short = Self.Payload(compressing: Self.bytes("x"))
        let long = Self.Payload(compressing: Self.text)
        let disabled = Self.Payload(compressing: Self.text, compression: .disabled)

        #expect(short.compression == .stored)
        #expect(short.bytes == Self.bytes("x"))
        #expect(long.compression == .deflate)
        #expect(long.bytes.count < Self.text.count)
        #expect(long.size == Cardinal(UInt(Self.text.count)))
        #expect(disabled.compression == .stored)
        #expect(disabled.checksum == long.checksum)
    }

    @Test func `the same values give the same bytes, streamed and held`() async throws {
        let entries = Self.compressed
        let stated = try entries.map { item, payload in
            (
                item,
                try Self.Payload(
                    compression: payload.compression,
                    checksum: payload.checksum,
                    size: payload.size,
                    bytes: payload.bytes
                )
            )
        }

        let first = try await Self.streamed(entries)
        let second = try await Self.streamed(stated)

        #expect(second == first)
        #expect(try Self.held(entries) == first)
    }

    @Test func `an entry added as a payload is the entry added as content`() throws {
        var archive = Self.Archive()
        for item in Self.items {
            try archive.add(
                path: item.path,
                data: item.content.map(\.underlying),
                metadata: try Self.metadata(item.mode)
            )
        }
        let added = archive.finalize().map(Byte.init(bitPattern:))

        #expect(try Self.held(Self.compressed) == added)
    }

    @Test func `content and modes are read back, and no entry has a data descriptor`() async throws {
        let bytes = try await Self.streamed(Self.compressed)
        let directory = try Self.Archive.Directory(bytes)

        #expect(directory.entries.map(\.path) == Self.items.map(\.path))
        for (entry, item) in zip(directory.entries, Self.items) {
            #expect(try directory.read(entry) == item.content)
            #expect(entry.mode == item.mode)
        }
        // SOURCE: PKWARE APPNOTE 4.3.7 and 4.4.4: the flags follow the signature and version; bit 3 defers.
        #expect(bytes[6].underlying & 0x08 == 0)
    }

    @Test func `a payload taken from an archive keeps the compressed bytes`() async throws {
        let first = try await Self.streamed(Self.compressed)
        let directory = try Self.Archive.Directory(first)

        let taken = try directory.entries.map { try directory.payload(of: $0) }
        let second = try await Self.streamed(Array(zip(Self.items, taken)))

        #expect(taken == Self.compressed.map(\.1))
        #expect(second == first)
    }

    @Test func `a payload is taken from an entry written with a data descriptor`() async throws {
        let trace = Trace()
        var writer = Self.Archive.Writer(Appended(trace: trace))
        var reader = Pieces(rest: Self.text[...], piece: 512)
        try await writer.add(path: "a", from: &reader)
        try await writer.finish()
        let directory = try Self.Archive.Directory(trace.bytes)

        let payload = try directory.payload(of: try #require(directory.entries.first))

        #expect(payload.compression == .deflate)
        #expect(payload.size == Cardinal(UInt(Self.text.count)))
    }

    @Test func `stored values that differ from their bytes are refused`() {
        let payload = Self.Payload(compressing: Self.text, compression: .disabled)

        #expect(throws: Self.Payload.Error.size(stated: 1, length: payload.size)) {
            try Self.Payload(compression: .stored, checksum: payload.checksum, size: 1, bytes: payload.bytes)
        }
        #expect(throws: Self.Payload.Error.checksum(stated: 0, found: payload.checksum)) {
            try Self.Payload(compression: .stored, checksum: 0, size: payload.size, bytes: payload.bytes)
        }
    }

    @Test func `deflated content without bytes is refused`() {
        #expect(throws: Self.Payload.Error.size(stated: 0, length: 0)) {
            try Self.Payload(compression: .deflate, checksum: 0, size: 0, bytes: [])
        }
    }

    @Test func `an entry that does not inflate to what it states gives no payload`() throws {
        let whole = Self.Payload(compressing: Self.text)
        let wrong = try Self.Payload(
            compression: .deflate,
            checksum: whole.checksum &+ 1,
            size: whole.size,
            bytes: whole.bytes
        )
        var archive = Self.Archive()
        try archive.add(path: "a", payload: wrong)
        let directory = try Self.Archive.Directory(archive.finalize().map(Byte.init(bitPattern:)))
        let entry = try #require(directory.entries.first)

        #expect(throws: Self.Archive.Directory.Error.checksum(expected: wrong.checksum, found: whole.checksum)) {
            try directory.payload(of: entry)
        }
    }

    @Test func `a payload over the limit is not taken`() throws {
        var archive = Self.Archive()
        try archive.add(path: "a", payload: Self.Payload(compressing: Self.text))
        let directory = try Self.Archive.Directory(archive.finalize().map(Byte.init(bitPattern:)))
        let entry = try #require(directory.entries.first)

        #expect(throws: Self.Archive.Directory.Error.limit(path: "a", size: entry.size)) {
            try directory.payload(of: entry, limit: 1)
        }
    }
}
