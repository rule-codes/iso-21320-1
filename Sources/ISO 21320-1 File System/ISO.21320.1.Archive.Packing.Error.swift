#if FileSystem
    public import File_System
    public import ISO_21320_1

    extension ISO.`21320`.`1`.Archive.Packing {

        public enum Error<Destination: Swift.Error>: Swift.Error {

            case destination(Destination)

            case archive(ISO.`21320`.`1`.Archive.Error)

            case stat(File.Path, Kernel.File.Stats.Error)

            case listing(File.Directory.Walk.Error)

            case open(File.Path, Kernel.File.Open.Error)

            case read(File.Path, Kernel.IO.Read.Error)

            case link(File.Path, File.System.Link.Read.Target.Error)

            case unsupported(File.Path)

            case cancelled
        }
    }

    extension ISO.`21320`.`1`.Archive.Packing.Error: Swift.Equatable where Destination: Swift.Equatable {}

    extension ISO.`21320`.`1`.Archive.Packing.Error {
        init(_ interruption: ISO.`21320`.`1`.Archive.Interruption<Never, Destination>) {
            switch interruption {
            case .destination(let error): self = .destination(error)
            case .archive(let error): self = .archive(error)
            }
        }

        init(_ interruption: ISO.`21320`.`1`.Archive.Interruption<Kernel.IO.Read.Error, Destination>, reading path: File.Path) {
            switch interruption {
            case .source(let error): self = .read(path, error)
            case .destination(let error): self = .destination(error)
            case .archive(let error): self = .archive(error)
            }
        }
    }
#endif
