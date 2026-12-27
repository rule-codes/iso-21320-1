#if FileSystem
    internal import Byte
    public import File_System
    public import ISO_21320_1
    internal import Cardinal
    internal import Stream
    internal import Time
    internal import _Concurrency

    extension ISO.`21320`.`1`.Archive.Source {

        @discardableResult
        public func unpack(
            into folder: File.Path,
            options: ISO.`21320`.`1`.Archive.Unpacking.Options = ISO.`21320`.`1`.Archive.Unpacking.Options()
        ) async throws(ISO.`21320`.`1`.Archive.Unpacking.Failure<Fault>) -> [File.Path] {
            var written: [File.Path] = []
            do throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
                try await unpack(into: folder, written: &written, options: options)
            } catch {
                throw ISO.`21320`.`1`.Archive.Unpacking.Failure(written: written, reason: error)
            }
            return written
        }

        private func unpack(
            into folder: File.Path,
            written: inout [File.Path],
            options: ISO.`21320`.`1`.Archive.Unpacking.Options
        ) async throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            try judge(options.limits)
            var items: [ISO.`21320`.`1`.Archive.Unpacking.Item] = []
            items.reserveCapacity(entries.count)
            for entry in entries {
                var item: ISO.`21320`.`1`.Archive.Unpacking.Item = try .init(entry, refusing: Fault.self)
                if item.kind == .symbolicLink { item.target = try await target(of: entry) }
                items.append(item)
            }
            do throws(File.System.Create.Directory.Error) {
                try File.System.Create.Directory.create(at: folder, intermediates: .created)
            } catch {
                if !error.isAlreadyExists { throw .directory(folder, error) }
            }
            let folded: Bool =
                switch options.names {
                case .exact: false
                case .folded: true
                case .detected: try isFolding(folder)
                }
            var plan = ISO.`21320`.`1`.Archive.Unpacking.Plan<Fault>(folder: folder, folded: folded)
            try plan.take(items)
            try plan.take(try plan.present(options.existing))
            if options.links == .inside {
                for item in plan.items where item.kind == .symbolicLink { try plan.confine(item) }
            }
            try await make(plan, written: &written)
        }

        private func judge(
            _ limits: ISO.`21320`.`1`.Archive.Unpacking.Limits
        ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            let count = Cardinal(UInt(clamping: entries.count))
            guard count <= limits.entries else { throw .entries(count) }
            var total: UInt = 0
            for entry in entries {
                let (sum, overflow) = total.addingReportingOverflow(UInt(clamping: entry.size))
                total = overflow ? .max : sum
                guard Cardinal(total) <= limits.size else { throw .size(Cardinal(total)) }
                let ratio = Cardinal(UInt(clamping: entry.size / max(1, entry.compressedSize)))
                if Cardinal(UInt(clamping: entry.size)) > limits.exempt, ratio >= limits.ratio { throw .ratio(entry.path) }
            }
        }

        private func reader(
            of entry: ISO.`21320`.`1`.Archive.Directory.Entry
        ) async throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) -> Reader {
            do throws(ISO.`21320`.`1`.Archive.Failure<Fault, Never>) { return try await read(entry) } catch {
                throw .archive(error)
            }
        }

        private func piece(
            from reader: inout Reader
        ) async throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) -> (bytes: [Byte], isLast: Bool) {
            guard !Task.isCancelled else { throw .cancelled }
            do throws(ISO.`21320`.`1`.Archive.Failure<Fault, Never>) {
                let read = try await [Byte].filled(capacity: 1 << 16) { output throws(ISO.`21320`.`1`.Archive.Failure<Fault, Never>) in
                    try await reader.read(into: &output)
                }
                return (read.bytes, read.value != nil)
            } catch {
                throw .archive(error)
            }
        }

        private func target(
            of entry: ISO.`21320`.`1`.Archive.Directory.Entry
        ) async throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) -> Swift.String {
            guard entry.size <= 4096 else { throw .link(entry.path) }
            var contents = try await reader(of: entry)
            var bytes: [UInt8] = []
            var isLast = false
            while !isLast {
                let piece = try await piece(from: &contents)
                bytes += piece.bytes.map { UInt8(bitPattern: $0) }
                isLast = piece.isLast
            }
            guard let target = Swift.String(validating: bytes, as: UTF8.self) else { throw .link(entry.path) }
            return target
        }

        private func isFolding(
            _ folder: File.Path
        ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) -> Bool {
            let stem = ".iso-21320-probe-\(UInt64.random(in: .min ... .max))"
            let probe: File.Path
            let other: File.Path
            do throws(File.Path.Component.Error) {
                probe = folder / (try File.Path.Component(stem + "-a"))
                other = folder / (try File.Path.Component(stem.uppercased() + "-A"))
            } catch {
                throw .name(ISO.`21320`.`1`.Name(stem))
            }
            do throws(File.System.Create.Directory.Error) {
                try File.System.Create.Directory.create(at: probe)
            } catch {
                throw .directory(probe, error)
            }
            let isFolding = File.System.Stat.exists(at: other)
            try delete(probe)
            return isFolding
        }

        private func make(
            _ plan: ISO.`21320`.`1`.Archive.Unpacking.Plan<Fault>,
            written: inout [File.Path]
        ) async throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            var directories: [(path: File.Path, item: ISO.`21320`.`1`.Archive.Unpacking.Item)] = []
            for item in plan.items where item.kind == .directory {
                guard !Task.isCancelled else { throw .cancelled }
                let path = try plan.path(item.components, of: item.entry.path)
                try makeDirectories(plan, item.components, of: item.entry.path, written: &written)
                directories.append((path, item))
            }
            for item in plan.items where item.kind == .file {
                guard !Task.isCancelled else { throw .cancelled }
                try makeDirectories(plan, item.components.dropLast(), of: item.entry.path, written: &written)
                let path = try plan.path(item.components, of: item.entry.path)
                try await makeFile(item, at: path, replaces: try plan.found(at: path) != nil)
                written.append(path)
            }
            let links = plan.items.filter { $0.kind == .symbolicLink }
            for item in links {
                try makeDirectories(plan, item.components.dropLast(), of: item.entry.path, written: &written)
                let path = try plan.path(item.components, of: item.entry.path)
                if try plan.found(at: path) != nil { try delete(path) }
            }
            for item in links {
                guard !Task.isCancelled else { throw .cancelled }
                let path = try plan.path(item.components, of: item.entry.path)
                try makeLink(item, at: path)
                written.append(path)
            }
            for (path, item) in directories.sorted(by: { $0.item.components.count > $1.item.components.count }) {
                try settle(item, at: path)
            }
        }

        private func makeDirectories(
            _ plan: ISO.`21320`.`1`.Archive.Unpacking.Plan<Fault>,
            _ components: some Swift.Collection<Swift.String>,
            of name: ISO.`21320`.`1`.Name,
            written: inout [File.Path]
        ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            for length in 0..<components.count {
                let path = try plan.path(components.prefix(length + 1), of: name)
                if let info = try plan.found(at: path) {
                    if info.type == .directory { continue }
                    if info.type == .symbolicLink && length + 1 < components.count { throw .throughLink(name) }
                    try delete(path)
                }
                do throws(File.System.Create.Directory.Error) {
                    try File.System.Create.Directory.create(at: path)
                } catch {
                    throw .directory(path, error)
                }
                written.append(path)
            }
        }

        private func delete(_ path: File.Path) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            do throws(File.System.Delete.Error) { try File.System.Delete.delete(at: path) } catch {
                throw .delete(path, error)
            }
        }

        private func writing<Value: ~Copyable>(
            _ path: File.Path,
            _ body: () throws(File.System.Write.Streaming.Error) -> Value
        ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) -> Value {
            do throws(File.System.Write.Streaming.Error) { return try body() } catch { throw .write(path, error) }
        }

        #if !os(Windows)
            private func dating(
                _ path: File.Path,
                _ body: () throws(Kernel.File.Times.Error) -> Void
            ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
                do throws(Kernel.File.Times.Error) { try body() } catch { throw .times(path, error) }
            }
        #endif

        private func makeFile(
            _ item: ISO.`21320`.`1`.Archive.Unpacking.Item,
            at path: File.Path,
            replaces: Bool
        ) async throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            let context = try writing(path) { () throws(File.System.Write.Streaming.Error) -> File.System.Write.Streaming.Context in
                try File.System.Write.Streaming.open(
                    path: path,
                    options: File.System.Write.Streaming.Options(
                        commit: .atomic(.init(strategy: replaces ? .replaceExisting : .noClobber))
                    )
                )
            }
            do throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
                var contents = try await reader(of: item.entry)
                var isLast = false
                while !isLast {
                    let piece = try await piece(from: &contents)
                    isLast = piece.isLast
                    try writing(path) { () throws(File.System.Write.Streaming.Error) in
                        try File.System.Write.Streaming.write(chunk: piece.bytes.span, to: context)
                    }
                }
                #if !os(Windows)
                    if let modified = item.modified {
                        try dating(path) { () throws(Kernel.File.Times.Error) in
                            try Kernel.File.Times.set(access: modified, modification: modified, on: context.descriptor)
                        }
                    }
                #endif
                try writing(path) { () throws(File.System.Write.Streaming.Error) in
                    try File.System.Write.Streaming.commit(context)
                }
            } catch {
                File.System.Write.Streaming.cleanup(context)
                throw error
            }
            try permit(item, at: path)
        }

        private func permit(
            _ item: ISO.`21320`.`1`.Archive.Unpacking.Item,
            at path: File.Path
        ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            guard let permissions = item.permissions else { return }
            do throws(File.System.Metadata.Permissions.Error) {
                try File.System.Metadata.Permissions.set(permissions, at: path)
            } catch {
                throw .permissions(path)
            }
        }

        private func makeLink(
            _ item: ISO.`21320`.`1`.Archive.Unpacking.Item,
            at path: File.Path
        ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            let target: File.Path
            do throws(File.Path.Error) { target = try File.Path(item.target) } catch { throw .link(item.entry.path) }
            do throws(File.System.Link.Symbolic.Error) {
                try File.System.Link.Symbolic.create(at: path, pointingTo: target)
            } catch {
                throw .symbolicLink(path, error)
            }
            #if !os(Windows)
                if let modified = item.modified {
                    try dating(path) { () throws(Kernel.File.Times.Error) in
                        try Kernel.File.Times.set(
                            access: modified,
                            modification: modified,
                            at: path.view,
                            symbolicLink: .unfollowed
                        )
                    }
                }
            #endif
        }

        private func settle(
            _ item: ISO.`21320`.`1`.Archive.Unpacking.Item,
            at path: File.Path
        ) throws(ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>) {
            #if !os(Windows)
                if let modified = item.modified {
                    try dating(path) { () throws(Kernel.File.Times.Error) in
                        try Kernel.File.Times.set(access: modified, modification: modified, at: path.view)
                    }
                }
            #endif
            try permit(item, at: path)
        }
    }
#endif
