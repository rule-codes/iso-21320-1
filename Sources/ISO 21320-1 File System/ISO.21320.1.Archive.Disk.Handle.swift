#if FileSystem
    internal import Byte
    internal import Cardinal
    internal import File_System
    internal import ISO_21320_1
    internal import Synchronization

    extension ISO.`21320`.`1`.Archive.Disk {

        final class Handle: Sendable {
            // SAFETY: A lock, because seeking and reading are two calls on one descriptor and the
            // source's reading closure is Sendable; an actor would suspend between no awaits.
            let handle: Mutex<File.Handle>

            init(_ handle: consuming File.Handle) {
                self.handle = Mutex(handle)
            }
        }
    }

    extension ISO.`21320`.`1`.Archive.Disk.Handle {

        func read(
            at position: Int,
            into output: inout OutputSpan<Byte>
        ) throws(ISO.`21320`.`1`.Archive.Disk.Error) {
            let capacity = output.freeCapacity
            let result: Result<[Byte], ISO.`21320`.`1`.Archive.Disk.Error> = handle.withLock { handle in
                do throws(Kernel.File.Seek.Error) { try handle.seek(to: Int64(position)) } catch {
                    return .failure(.seek(error))
                }
                do throws(Kernel.IO.Read.Error) {
                    return .success(try handle.read(count: Cardinal(UInt(clamping: capacity))))
                } catch {
                    return .failure(.read(error))
                }
            }
            switch result {
            case .success(let bytes):
                for byte in bytes where !output.isFull { output.append(byte) }

            case .failure(let error): throw error
            }
        }
    }
#endif
