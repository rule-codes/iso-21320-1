#if FileSystem
    public import ISO_21320_1

    extension ISO.`21320`.`1`.Archive.Unpacking {

        public enum Links: Sendable, Hashable {

            case inside

            case anywhere
        }
    }
#endif
