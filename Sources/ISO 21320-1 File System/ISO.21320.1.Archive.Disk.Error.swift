#if FileSystem
    public import File_System
    public import ISO_21320_1

    extension ISO.`21320`.`1`.Archive.Disk {

        public enum Error: Swift.Error {

            case open(Kernel.File.Open.Error)

            case stat(Kernel.File.Stats.Error)

            case seek(Kernel.File.Seek.Error)

            case read(Kernel.IO.Read.Error)
        }
    }

    extension ISO.`21320`.`1`.Archive.Disk.Error: Swift.Equatable {}
#endif
