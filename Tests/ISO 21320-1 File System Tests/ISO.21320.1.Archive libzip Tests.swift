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

        struct Verdict {
            let archive: String
            let libzip: String
            let expected: String
            let reason: String

            var differs: Bool {
                libzip == "refuses" ? expected.hasPrefix("reads") : expected != libzip
            }
        }

        static let folder =
            #filePath
            .split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "\\" }
            .dropLast(2)
            .joined(separator: "/") + "/Fixtures/libzip"

        static func verdicts() throws -> [Verdict] {
            let list = try File.System.Read.Full.bytes(at: try File.Path(folder + "/verdicts.tsv"))
            return String(decoding: list.map(\.underlying), as: UTF8.self)
                .split(whereSeparator: \.isNewline)
                .dropFirst()
                .map { line in
                    let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                    return Verdict(archive: columns[0], libzip: columns[1], expected: columns[3], reason: columns[4])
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
        func `every archive of libzip has a line, and a reason exactly where the verdicts differ`() throws {
            let verdicts = try Self.verdicts()
            let archives = try File.Directory(try File.Path(Self.folder)).files()
                .map { $0.path.description.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? "" }
                .filter { $0.hasSuffix(".zip") }

            #expect(verdicts.count == 199)
            #expect(verdicts.map(\.archive).sorted() == archives.sorted())
            for verdict in verdicts {
                #expect(verdict.reason.isEmpty != verdict.differs, "\(verdict.archive)")
            }
        }

        @Test
        func `every archive of libzip gets its verdict, whole and from a file`() async throws {
            for verdict in try Self.verdicts() {
                let path = try File.Path(Self.folder + "/" + verdict.archive)
                #expect(Self.whole(path) == verdict.expected, "\(verdict.archive)")
                let pieces = await Self.pieces(path)
                #expect(pieces == verdict.expected, "\(verdict.archive) from a file")
            }
        }
    }
#endif
