#if FileSystem && !os(Windows)
    import Byte
    import Cardinal
    import File_System
    import File_System_Test_Support
    import Stream
    import Standard_Library_Extensions_Test_Support
    import Testing

    @testable import ISO_21320_1
    @testable import ISO_21320_1_File_System

    @Suite(.hang)
    struct `ISO.21320.1.Archive Disk Tests` {
        typealias Tests = `ISO.21320.1.Archive File System Tests`

        typealias Archive = ISO.`21320`.`1`.Archive

        enum Fault: Swift.Error { case refused }

        struct Changing: Stream.Writer {
            var writes = 0
            let change: @Sendable (Int) -> Bool

            mutating func write(_ piece: Span<Byte>) async throws(Fault) {
                writes += 1
                guard change(writes) else { throw .refused }
            }

            consuming func finish(_ piece: Span<Byte>, _ end: Void) async throws(Fault) { try await write(piece) }

            consuming func close() async {}
        }

        static func label(_ error: any Swift.Error) -> String {
            String(describing: error).split(separator: "(").first.map(String.init) ?? ""
        }

        static func entry(
            _ name: String,
            _ content: String = "x",
            _ kind: ISO.`21320`.`1`.Mode.Kind = .file
        ) throws -> (ISO.`21320`.`1`.Name, String, ISO.`21320`.`1`.Metadata) {
            (.init(name), content, try Tests.metadata(kind, kind == .directory ? 0o755 : 0o644))
        }

        static func bytes(_ entries: [(ISO.`21320`.`1`.Name, String, ISO.`21320`.`1`.Metadata)]) throws -> [Byte] {
            var archive = Archive()
            for (name, content, metadata) in entries {
                try archive.add(path: name, content: content, compression: .disabled, metadata: metadata)
            }
            return archive.finalize().map(Byte.init(bitPattern:))
        }

        static func unpacked(
            _ bytes: [Byte],
            into out: File.Path,
            options: Archive.Unpacking.Options = .init(),
            _ change: @escaping @Sendable () throws -> Void = {}
        ) async throws -> String {
            let second: Int
            do throws(Archive.Directory.Error) {
                second = try Archive.Directory(bytes).entries.dropFirst().first?.record.offset ?? bytes.count
            } catch {
                second = bytes.count
            }
            let source = try await Archive.Source<Fault>(count: Cardinal(UInt(bytes.count))) { position, output throws(Fault) in
                if position > 30 && position < second {
                    do { try change() } catch { throw .refused }
                }
                for byte in bytes.dropFirst(position).prefix(output.freeCapacity) { output.append(byte) }
            }
            do throws(Archive.Unpacking.Failure<Fault>) {
                try await source.unpack(into: out, options: options)
                return "done"
            } catch {
                return label(error.reason)
            }
        }

        static func packed(_ root: File.Path, _ change: @escaping @Sendable (Int) -> Bool = { _ in true }) async -> String {
            var writer = Archive.Writer(Changing(change: change))
            do throws(Archive.Packing.Error<Fault>) {
                try await writer.add(contentsOf: root, compression: .disabled)
                return "done"
            } catch {
                return label(error)
            }
        }

        static func file(_ root: File.Path, into archive: File.Path, replaces: Bool = false) async -> String {
            do throws(Archive.Packing.Error<File.System.Write.Streaming.Error>) {
                try await Archive.pack(root, into: archive, options: .init(replaces: replaces))
                return "done"
            } catch {
                return label(error)
            }
        }

        static func opened(_ archive: File.Path, into out: File.Path) async -> String {
            do throws(Archive.Unpacking.Failure<Archive.Disk.Error>) {
                try await Archive.unpack(archive, into: out)
                return "done"
            } catch {
                guard case .archive(.source(let fault)) = error.reason else { return label(error.reason) }
                return label(fault)
            }
        }

        static func cancel() { unsafe withUnsafeCurrentTask { unsafe $0?.cancel() } }

        @Test func `what cannot be packed is a typed error and leaves nothing`() async throws {
            try await File.Directory.temporary { directory in
                let root = directory.path
                let zip = try Tests.child(root, "a.zip")
                try File.System.Create.Directory.create(at: Tests.child(root, "tree"))
                try File.System.Create.Directory.create(at: Tests.child(root, "folder"))
                try Tests.write("x", to: Tests.child(root, "tree/x"))
                let tree = try Tests.child(root, "tree")

                #expect(await Self.file(tree, into: try Tests.child(root, "missing/a.zip")) == "destination")
                #expect(await Self.file(try Tests.child(root, "missing"), into: zip) == "stat")
                #expect(await Self.file(tree, into: try Tests.child(root, "folder"), replaces: true) == "destination")
                try Tests.shell("mkfifo '\(tree)/pipe'")
                #expect(await Self.file(tree, into: zip) == "unsupported")
                try Tests.shell("rm '\(tree)/pipe' && touch '\(tree)/a\\b'")
                #expect(await Self.file(tree, into: zip) == "unsupported")
                #expect(try Tests.names(root) == ["folder", "tree", "tree/a\\b", "tree/x"])
            }
        }

        @Test(arguments: [
            ("rm b && mkdir b", "read"), ("rm b", "open"), ("rm c", "link"), ("true", "done"),
        ])
        func `a tree that changes while it is packed is a typed error`(script: String, reason: String) async throws {
            try await File.Directory.temporary { directory in
                let root = directory.path
                try Tests.shell("cd '\(root)' && echo a > a && echo b > b && ln -s a c && mkdir d")

                #expect(
                    await Self.packed(root) { write in
                        do { if write == 1 { try Tests.shell("cd '\(root)' && \(script)") } } catch { return false }
                        return true
                    } == reason
                )
            }
        }

        @Test func `a destination that refuses or a cancelled task stops the packing of a tree`() async throws {
            try await File.Directory.temporary { directory in
                let root = directory.path
                try Tests.shell("cd '\(root)' && mkdir a && echo b > b")
                let file = try Tests.child(root, "b")
                let folder = try Tests.child(root, "a")
                try Tests.shell("mkdir '\(folder)/c'")

                #expect(await Self.packed(folder) { _ in false } == "destination")
                #expect(await Self.packed(file) { _ in false } == "destination")
                let task = Task {
                    await Self.packed(root) { _ in
                        Self.cancel()
                        return true
                    }
                }
                #expect(await task.value == "cancelled")

                var writer = Archive.Writer(Changing { _ in false })
                await #expect(throws: Archive.Failure<Never, Fault>.self) { try await writer.add(path: "x", data: []) }
                for path in [folder, file] {
                    do throws(Archive.Packing.Error<Fault>) {
                        try await writer.add(contentsOf: path)
                        Issue.record("a broken archive took \(path)")
                    } catch {
                        guard case .archive(.unfinished) = error else {
                            Issue.record("\(error)")
                            continue
                        }
                    }
                }
            }
        }

        @Test func `an archive that cannot be read is a typed error`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                let zip = try Tests.child(directory.path, "a.zip")

                #expect(await Self.opened(zip, into: out) == "stat")
                #expect(await Self.opened(directory.path, into: out) == "read")
                #if os(Linux)
                    #expect(await Self.opened(File.Path("/proc/sys/vm/compact_memory"), into: out) == "open")
                #endif
                #expect(!File.System.Stat.exists(at: out))
            }
        }

        @Test func `a target folder that cannot be made or written is a typed error`() async throws {
            try await File.Directory.temporary { directory in
                let bytes = try Self.bytes([Self.entry("a")])
                try Tests.write("x", to: Tests.child(directory.path, "file"))

                #expect(try await Self.unpacked(bytes, into: Tests.child(directory.path, "file/out")) == "directory")
                #expect(try await Self.unpacked(bytes, into: Tests.child(directory.path, "file")) == "directory")
                try Tests.shell("cd '\(directory.path)' && mkdir real && ln -s real link")
                #expect(try await Self.unpacked(bytes, into: Tests.child(directory.path, "link")) == "done")
                #expect(try Tests.names(Tests.child(directory.path, "real")) == ["a"])
                #if os(Linux)
                    #expect(try await Self.unpacked(bytes, into: File.Path("/proc")) == "directory")
                    #expect(try await Self.unpacked(bytes, into: File.Path("/proc"), options: .init(names: .exact)) == "write")
                    let nested = try Self.bytes([Self.entry("iso-21320/a")])
                    #expect(try await Self.unpacked(nested, into: File.Path("/proc"), options: .init(names: .exact)) == "directory")
                #endif
            }
        }

        static let hostile: [([(String, String, ISO.`21320`.`1`.Mode.Kind)], String)] = [
            ([("folder/", "data", .file)], "kind"),
            ([("pipe", "", .other(0o010000))], "kind"),
            ([("a\u{1}b", "x", .file)], "name"),
            ([(String(repeating: "n", count: 300), "x", .file)], "stat"),
            ([("link", String(repeating: "a", count: 4097), .symbolicLink)], "link"),
            ([("link", String(repeating: "a", count: 4096), .symbolicLink)], "symbolicLink"),
            ([("link", "", .symbolicLink)], "link"),
        ]

        @Test(arguments: hostile.indices)
        func `an entry the disk cannot hold is a typed error`(index: Int) async throws {
            let (entries, reason) = Self.hostile[index]
            try await File.Directory.temporary { directory in
                let bytes = try Self.bytes(entries.map { try Self.entry($0, $1, $2) })
                let out = try Tests.child(directory.path, "out")

                #expect(try await Self.unpacked(bytes, into: out, options: .init(links: .anywhere)) == reason)
                #expect(try Tests.names(directory.path).allSatisfy { $0 == "out" })
            }
        }

        @Test func `a link target that is not text is refused`() async throws {
            try await File.Directory.temporary { directory in
                var bytes = try Self.bytes([Self.entry("l", "x", .symbolicLink)])
                var archive = Archive()
                try archive.add(path: "l", data: [0xFF], compression: .disabled, metadata: Tests.metadata(.symbolicLink))
                bytes = archive.finalize().map(Byte.init(bitPattern:))

                #expect(try await Self.unpacked(bytes, into: Tests.child(directory.path, "out")) == "link")
                bytes[0] = Byte(bitPattern: 0)
                #expect(try await Self.unpacked(bytes, into: Tests.child(directory.path, "out")) == "archive")
            }
        }

        @Test func `sizes whose sum is no number are above every smaller limit`() async throws {
            var output: [UInt8] = []
            for name in UInt8(0x61)...0x63 {
                Archive.Record(
                    made: 0x031E,
                    flags: 0,
                    method: 8,
                    time: 0,
                    date: 0x0021,
                    checksum: 0,
                    compressed: 0,
                    size: .max,
                    offset: 0,
                    hints: 0,
                    attributes: 0,
                    name: [Byte(bitPattern: name)],
                    comment: [],
                    modified: nil,
                    fields: []
                ).writeCentral(to: &output)
            }
            Archive.End(count: 3, size: output.count, offset: 0).write(comment: [], to: &output)
            let bytes = output.map(Byte.init(bitPattern:))
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                let limits = { (size: Cardinal) in Archive.Unpacking.Limits(size: size, ratio: Cardinal(UInt.max), exempt: Cardinal(UInt.max)) }

                #expect(try await Self.unpacked(bytes, into: out, options: .init(limits: limits(Cardinal(UInt.max - 1)))) == "size")
                #expect(!File.System.Stat.exists(at: out))
                #expect(try await Self.unpacked(bytes, into: out, options: .init(limits: limits(Cardinal(UInt.max)))) == "archive")
            }
        }

        static let changes: [(String, Archive.Unpacking.Options, String)] = [
            ("echo y > first", .init(), "write"),
            ("rm -r empty", .init(), "times"),
            ("mkdir -p x && ln -s x sub", .init(), "throughLink"),
            ("cd .. && rm -r out", .init(), "write"),
            ("rm link && mkdir link && echo y > link/y", .init(existing: .replaced), "delete"),
            ("mkdir sub", .init(), "done"),
            ("echo y > sub", .init(), "done"),
            ("true", .init(existing: .replaced), "done"),
        ]

        @Test(arguments: changes.indices)
        func `a folder that changes while it is unpacked into is a typed error`(index: Int) async throws {
            let (script, options, reason) = Self.changes[index]
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                try Tests.shell("mkdir '\(out)'")
                if options.existing == .replaced { try Tests.shell("echo old > '\(out)/link'; echo old > '\(out)/empty'") }
                let bytes = try Self.bytes([
                    Self.entry("first"), Self.entry("empty/", "", .directory), Self.entry("sub/deep/second"),
                    Self.entry("link", "first", .symbolicLink),
                ])

                let result = try await Self.unpacked(bytes, into: out, options: options) {
                    try Tests.shell("cd '\(out)' && \(script)")
                }
                #expect(result == reason)
            }
        }

        @Test func `a folder that is gone and had no time is a typed error of its permissions`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                var bytes = try Self.bytes([Self.entry("first"), Self.entry("empty/", "", .directory)])
                for start in bytes.indices {
                    switch Archive.Directory.integer(in: bytes, at: start) as UInt32? {
                    case 0x0201_4B50: bytes[start + 14] = Byte(bitPattern: 0)
                    case 0x0403_4B50: bytes[start + 12] = Byte(bitPattern: 0)
                    default: continue
                    }
                }

                #expect(try await Self.unpacked(bytes, into: out) { try Tests.shell("rm -r '\(out)/empty'") } == "permissions")
            }
        }

        @Test(arguments: [1, 200_000])
        func `a task cancelled while an entry is read leaves nothing of it`(count: Int) async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                let bytes = try Self.bytes([Self.entry("a", String(repeating: "a", count: count)), Self.entry("b")])
                let task = Task { try await Self.unpacked(bytes, into: out) { Self.cancel() } }

                #expect(try await task.value == "cancelled")
                #expect(try Tests.names(out) == [])
            }
        }

        @Test func `what was written is returned, folders without an entry included, with the times of the archive`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                let zip = try Tests.child(directory.path, "a.zip")
                let bytes = try Self.bytes([
                    Self.entry("full/", "data", .directory), Self.entry("plain/", "", .file), Self.entry("sub/file"),
                    Self.entry("links/link", "../sub", .symbolicLink),
                ])
                try File.System.Write.Streaming.write(bytes, to: zip)
                let limits = Archive.Unpacking.Limits(entries: 4, size: 11)

                let written = try await Archive.unpack(zip, into: out, options: .init(limits: limits))

                #expect(try written == ["full", "plain", "sub", "sub/file", "links", "links/link"].map { try Tests.child(out, $0) })
                #expect(try Tests.names(out) == ["full", "links", "links/link", "plain", "sub", "sub/file"])
                for name in ["full", "plain", "sub/file", "links/link"] {
                    #expect(try Tests.info(Tests.child(out, name)).times.modification.seconds == 315_532_800, "\(name)")
                }
                #expect(try await Self.unpacked(Self.bytes([Self.entry("full/", "", .directory)]), into: out) == "done")
            }
        }

        @Test func `a task cancelled before it unpacks folders makes none`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                let bytes = try Self.bytes([Self.entry("a/", "", .directory)])
                let task = Task {
                    Self.cancel()
                    return try await Self.unpacked(bytes, into: out)
                }

                #expect(try await task.value == "cancelled")
                #expect(try Tests.names(out) == [])
            }
        }

        @Test func `names that differ in case are two files where the caller asks for exact names`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                let bytes = try Self.bytes([Self.entry("Read.me", "1"), Self.entry("read.ME", "2")])

                #expect(try await Self.unpacked(bytes, into: out, options: .init(names: .folded)) == "duplicate")
                #if os(Linux)
                    #expect(try await Self.unpacked(bytes, into: out, options: .init(names: .exact)) == "done")
                    #expect(try Tests.names(out) == ["Read.me", "read.ME"])
                #endif
            }
        }

        @Test func `what is in the way of an entry is refused, kept or replaced as asked`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                try Tests.shell("mkdir -p '\(out)/there' && cd '\(out)' && echo old > file && ln -s there link && mkdir full")
                let under = try Self.bytes([Self.entry("file/x"), Self.entry("there/", "", .directory), Self.entry("there/y")])
                let over = try Self.bytes([Self.entry("full")])
                let folders = try Self.bytes([Self.entry("file/", "", .directory), Self.entry("link/", "", .directory)])

                #expect(try await Self.unpacked(under, into: out) == "exists")
                #expect(try await Self.unpacked(under, into: out, options: .init(existing: .replaced)) == "exists")
                #expect(try await Self.unpacked(over, into: out, options: .init(existing: .replaced)) == "exists")
                #expect(try Tests.names(out) == ["file", "full", "link", "there"])
                #expect(try await Self.unpacked(under, into: out, options: .init(existing: .kept)) == "done")
                #expect(try Tests.names(out) == ["file", "full", "link", "there", "there/y"])
                #expect(try await Self.unpacked(folders, into: out, options: .init(existing: .replaced)) == "done")
                #expect(try Tests.info(Tests.child(out, "file")).type == .directory)
                #expect(try Tests.info(Tests.child(out, "link")).type == .directory)
            }
        }

        @Test func `a link is followed through what is already on disk`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                try Tests.shell("mkdir -p '\(out)/sub' && cd '\(out)' && ln -s ../../elsewhere sub/way && ln -s sub near")
                let unpack = { target in
                    try await Self.unpacked(
                        Self.bytes([Self.entry("file"), Self.entry("new", target, .symbolicLink)]),
                        into: out,
                        options: .init(existing: .replaced)
                    )
                }

                #expect(try await unpack("sub/way") == "link")
                #expect(try await unpack("near/way") == "link")
                #expect(try await unpack("near/../file") == "done")
                #expect(try await unpack(String(repeating: "n", count: 300)) == "done")
            }
        }

        @Test func `a chain of more than forty links is refused`() async throws {
            for (count, reason) in [(40, "done"), (41, "done"), (42, "link")] {
                try await File.Directory.temporary { directory in
                    let entries = try (0..<count).map { try Self.entry("l\($0)", "l\($0 + 1)", .symbolicLink) }

                    #expect(try await Self.unpacked(Self.bytes(entries), into: Tests.child(directory.path, "out")) == reason)
                }
            }
        }

        @Test func `an entry without a mode gets the permissions of a new file`() async throws {
            try await File.Directory.temporary { directory in
                let out = try Tests.child(directory.path, "out")
                let plain = ISO.`21320`.`1`.Metadata(timestamp: try ISO.`21320`.`1`.Timestamp(date: 0x0021, time: 0))
                try Tests.write("new", to: Tests.child(directory.path, "new"))

                #expect(try await Self.unpacked(Self.bytes([("a", "x", plain)]), into: out) == "done")
                #expect(try Tests.info(Tests.child(out, "a")).permissions == Tests.info(Tests.child(directory.path, "new")).permissions)
            }
        }

        @Test func `a folder folds case where a name is found in the other case`() async throws {
            try await File.Directory.temporary { directory in
                let bytes = try Self.bytes([Self.entry("a")])
                let source = try await Archive.Source<Fault>(count: Cardinal(UInt(bytes.count))) { position, output throws(Fault) in
                    for byte in bytes.dropFirst(position).prefix(output.freeCapacity) { output.append(byte) }
                }
                try Tests.shell("mkdir '\(directory.path)/PROBE-A'")

                #expect(try source.isFolding(directory.path, probe: "probe"))
                #if os(Linux)
                    #expect(try !source.isFolding(directory.path, probe: "other"))
                #endif
                #expect(try Tests.names(directory.path) == ["PROBE-A"])
                do throws(Archive.Unpacking.Error<Fault>) {
                    _ = try source.isFolding(directory.path, probe: "no/name")
                    Issue.record("a path was taken for a name")
                } catch {
                    #expect(Self.label(error) == "name")
                }
            }
        }
    }
#endif
