#if FileSystem
    public import File_System
    public import ISO_21320_1

    extension ISO.`21320`.`1`.Archive.Unpacking {

        public struct Failure<Fault: Swift.Error>: Swift.Error {

            public let written: [File.Path]

            public let reason: ISO.`21320`.`1`.Archive.Unpacking.Error<Fault>
        }
    }

    extension ISO.`21320`.`1`.Archive.Unpacking.Failure: Swift.Equatable where Fault: Swift.Equatable {}
#endif
