#if FileSystem
    import Byte
    import File_System
    import Stream
    import Standard_Library_Extensions_Test_Support
    import Testing

    import ISO_21320_1
    import ISO_21320_1_File_System

    @Suite(.hang)
    struct `ISO.21320.1.Archive libzip Tests` {
        typealias Archive = ISO.`21320`.`1`.Archive

        static let folder =
            #filePath
            .split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "\\" }
            .dropLast(2)
            .joined(separator: "/") + "/Fixtures/libzip"

        static let damaged: [String: Set<String>] = [
            "checksum": [
                "gap-add", "gap-delete", "gap-replace", "gap", "incons-data", "incons-entry-overlaps-cd",
                "incons-overlap-shared-data", "incons-overlap", "stored-crc-error",
            ],
            "contradiction": [
                "incons-central-compression-method", "incons-central-compsize-larger-toolarge", "incons-central-compsize-larger",
                "incons-central-compsize-smaller", "incons-central-crc", "incons-central-date", "incons-central-size-larger",
                "incons-ef-local-dupe-zip64-v1", "incons-local-compression-method", "incons-local-compsize-larger",
                "incons-local-compsize-smaller", "incons-local-crc", "incons-local-filename-missing",
                "incons-local-filename-short", "incons-local-filename", "incons-local-size-larger", "incons-trailing-garbage",
            ],
            "deflate": [
                "deflated-data-error", "incons-descriptor-overlap", "zip64-local-both-sizes",
            ],
            "disks": [
                "multidisk"
            ],
            "extra": [
                "incons-ef-central-size-wrong", "incons-ef-local-id-size", "incons-ef-local-size",
            ],
            "signature": [
                "incons-central-magic-bad", "incons-central-magic-bad2", "incons-local-magic-bad", "junk-at-start",
                "zip-in-archive-comment", "zip64-in-archive-comment",
            ],
            "size": [
                "incons-stored-data-shorter", "incons-stored-size",
            ],
            "surplus": [
                "incons-central-file-comment-shorter", "incons-eocd64", "incons-file-count-low",
            ],
            "truncated": [
                "incons-archive-comment-longer", "incons-cdoffset", "incons-cdsize-large", "incons-cdsize-small",
                "incons-central-file-comment-longer", "incons-file-count-high", "incons-local-filename-long",
                "incons-zip64-checkcons-overflow",
            ],
            "unterminated": [
                "bogus", "incons-eocd-magic-bad", "testfile-truncated",
            ],
        ]

        static func archives() throws -> [String] {
            try File.Directory(try File.Path(folder)).files()
                .map { $0.path.description.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? "" }
                .filter { $0.hasSuffix(".zip") }
                .map { String($0.dropLast(4)) }
        }

        static func expected(of archive: String, holding bytes: [UInt8]) -> String {
            let entries = Central.records(in: bytes)
            return if entries.contains(where: \.isEncrypted) {
                "encrypted"
            } else if entries.contains(where: { $0.method != 0 && $0.method != 8 }) {
                "compression"
            } else if entries.contains(where: { String(validating: $0.name, as: UTF8.self) == nil }) {
                "name"
            } else {
                damaged.first { $0.value.contains(archive) }?.key ?? "reads \(entries.count)"
            }
        }

        static func name(of error: any Swift.Error) -> String {
            String(describing: error).split(separator: "(").first.map(String.init) ?? ""
        }

        static func whole(_ path: File.Path) -> String {
            do throws(any Swift.Error) {
                let directory = try Archive.Directory(try File.System.Read.Full.bytes(at: path))
                for entry in directory.entries { _ = try directory.read(entry) }
                return "reads \(directory.entries.count)"
            } catch {
                return name(of: error)
            }
        }

        static func pieces(_ path: File.Path) async -> String {
            do throws(Archive.Failure<Archive.Disk.Error, Never>) {
                let source = try await Archive.Source(contentsOf: path)
                for entry in source.entries {
                    var reader = try await source.read(entry)
                    var isEnded = false
                    while !isEnded {
                        let piece = try await [Byte].filled(capacity: 65_536) { output throws(Archive.Failure<Archive.Disk.Error, Never>) in
                            try await reader.read(into: &output)
                        }
                        isEnded = piece.value != nil
                    }
                }
                return "reads \(source.entries.count)"
            } catch {
                guard case .directory(let refusal) = error else { return name(of: error) }
                return name(of: refusal)
            }
        }

        @Test
        func `every archive of libzip is read, or refused for what it holds or how it is damaged`() async throws {
            let archives = try Self.archives()
            #expect(archives.count == 199)
            #expect(Self.damaged.values.reduce(0) { $0 + $1.count } == 55)
            #expect(Self.damaged.values.reduce(into: Set()) { $0.formUnion($1) }.subtracting(archives) == [])
            for archive in archives {
                let path = try File.Path(Self.folder + "/" + archive + ".zip")
                let expected = Self.expected(of: archive, holding: try File.System.Read.Full.bytes(at: path).map(\.underlying))
                #expect(Self.whole(path) == expected, "\(archive)")
                let pieces = await Self.pieces(path)
                #expect(pieces == expected, "\(archive) from a file")
            }
        }
    }

    extension `ISO.21320.1.Archive libzip Tests` {
        struct Central {
            let isEncrypted: Bool
            let method: Int
            let name: ArraySlice<UInt8>

            static func records(in bytes: [UInt8]) -> [Self] {
                bytes.indices.dropLast(45).filter { bytes[$0] == 0x50 && bytes[$0...].starts(with: [0x50, 0x4B, 0x01, 0x02]) }.map { start in
                    let record = bytes[start...]
                    let length = Int(record[start + 28]) | Int(record[start + 29]) << 8
                    return Self(
                        isEncrypted: record[start + 8] & 1 != 0,
                        method: Int(record[start + 10]) | Int(record[start + 11]) << 8,
                        name: record.dropFirst(46).prefix(length)
                    )
                }
            }
        }
    }
#endif
