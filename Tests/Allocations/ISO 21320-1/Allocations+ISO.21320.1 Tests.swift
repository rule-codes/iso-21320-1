#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import Byte
    import ISO_21320_1
    import Stream
    import Testing

    extension Allocations {
        // CEILING: The archive keeps the entry, and IETF RFC 1951 compresses the data in its own buffers before
        //   the entry is stored when compression does not make it smaller.
        @Test
        func `ISO.21320.1.Archive.add(path:data:compression:metadata:) stores the entry`() {
            let data: [UInt8] = [1, 2, 3]
            Self.record("ISO.`21320`.`1`.Archive.add(path:data:compression:metadata:)", expected: 14) {
                var archive = ISO.`21320`.`1`.Archive()
                do throws(ISO.`21320`.`1`.Archive.Error) {
                    try archive.add(path: "a", data: data)
                } catch {}
                Benchmark.consume(archive)
            }
        }

        // CEILING: The archive keeps the entry and its bytes, and IETF RFC 1951 compresses them in its own
        //   buffers before the entry is stored when compression does not make it smaller.
        @Test
        func `ISO.21320.1.Archive.add(path:content:compression:metadata:) stores the entry`() {
            Self.record("ISO.`21320`.`1`.Archive.add(path:content:compression:metadata:)", expected: 15) {
                var archive = ISO.`21320`.`1`.Archive()
                do throws(ISO.`21320`.`1`.Archive.Error) {
                    try archive.add(path: "a", content: "abc")
                } catch {}
                Benchmark.consume(archive)
            }
        }

        // CEILING: The archive's bytes are one array that grows as the records are written. Reserving it
        //   in one piece would need the size of every record counted a second time by hand.
        @Test
        func `ISO.21320.1.Archive.finalize() writes an empty archive`() {
            Self.record("ISO.`21320`.`1`.Archive.finalize()", expected: 2) {
                let archive = ISO.`21320`.`1`.Archive()
                Benchmark.consume(archive.finalize())
            }
        }

        // CEILING: IETF RFC 1951 compresses the content in buffers of its own, and the payload keeps a copy of the
        //   content where that is not smaller.
        @Test
        func `ISO.21320.1.Archive.Payload.init(compressing:compression:) compresses content`() {
            let content = ([1, 2, 3] as [UInt8]).map(Byte.init(bitPattern:))
            Self.record("ISO.`21320`.`1`.Archive.Payload.init(compressing:compression:)", expected: 7) {
                Benchmark.consume(ISO.`21320`.`1`.Archive.Payload(compressing: content))
            }
        }

        // CEILING: The entry keeps its name as bytes, and the archive's entries are one array, which grows for it.
        @Test
        func `ISO.21320.1.Archive.add(path:payload:metadata:) stores the entry`() {
            let payload = ISO.`21320`.`1`.Archive.Payload(
                compressing: ([1, 2, 3] as [UInt8]).map(Byte.init(bitPattern:)),
                compression: .disabled
            )
            let path: ISO.`21320`.`1`.Name = "a"
            Self.record("ISO.`21320`.`1`.Archive.add(path:payload:metadata:)", expected: 2) {
                var archive = ISO.`21320`.`1`.Archive()
                do throws(ISO.`21320`.`1`.Archive.Error) {
                    try archive.add(path: path, payload: payload)
                } catch {}
                Benchmark.consume(archive)
            }
        }

        // CEILING: The writer builds the local header in an array, keeps the record for the central directory,
        //   and hands the destination the header's bytes.
        @Test
        func `ISO.21320.1.Archive.Writer.add(path:payload:metadata:) writes the entry`() async {
            let payload = ISO.`21320`.`1`.Archive.Payload(
                compressing: ([1, 2, 3] as [UInt8]).map(Byte.init(bitPattern:)),
                compression: .disabled
            )
            let path: ISO.`21320`.`1`.Name = "a"
            await Self.record("ISO.`21320`.`1`.Archive.Writer.add(path:payload:metadata:)", expected: 7) {
                var writer = ISO.`21320`.`1`.Archive.Writer(Discarding())
                do throws(ISO.`21320`.`1`.Archive.Failure<Never, Never>) {
                    try await writer.add(path: path, payload: payload)
                } catch {}
                await writer.close()
            }
        }

        // CEILING: Reading the local header and inflating take arrays of their own, and the payload keeps a
        //   copy of the entry's bytes.
        @Test
        func `ISO.21320.1.Archive.Directory.payload(of:limit:) takes an entry's data`() {
            do throws(any Swift.Error) {
                var archive = ISO.`21320`.`1`.Archive()
                try archive.add(path: "a", data: [1, 2, 3])
                let directory = try ISO.`21320`.`1`.Archive.Directory(archive.finalize().map(Byte.init(bitPattern:)))
                let entry = directory.entries[0]
                Self.record("ISO.`21320`.`1`.Archive.Directory.payload(of:limit:)", expected: 3) {
                    do throws(ISO.`21320`.`1`.Archive.Directory.Error) {
                        Benchmark.consume(try directory.payload(of: entry))
                    } catch {
                        Benchmark.consume(error)
                    }
                }
            } catch {
                Issue.record(error)
            }
        }

        static let empty: [UInt8] = ISO.`21320`.`1`.Archive().finalize()

        // CEILING: The source reads the end record into arrays of its own and keeps the closure that reads.
        @Test
        func `ISO.21320.1.Archive.Source.init(count:read:) opens an empty archive`() async {
            precondition(Self.empty.count == 22)
            await Self.record("ISO.`21320`.`1`.Archive.Source.init(count:read:)", expected: 4) {
                do throws(ISO.`21320`.`1`.Archive.Failure<Never, Never>) {
                    let source = try await ISO.`21320`.`1`.Archive.Source<Never>(count: 22) { position, output in
                        for byte in Self.empty[position...] where !output.isFull {
                            output.append(Byte(bitPattern: byte))
                        }
                    }
                    Benchmark.consume(source)
                } catch {
                    Benchmark.consume(error)
                }
            }
        }
    }

    private struct Discarding: Stream.Writer {
        mutating func write(_ piece: Span<Byte>) async throws(Never) {}

        consuming func finish(_ piece: Span<Byte>, _ end: Void) async throws(Never) {}

        consuming func close() async {}
    }
#endif
