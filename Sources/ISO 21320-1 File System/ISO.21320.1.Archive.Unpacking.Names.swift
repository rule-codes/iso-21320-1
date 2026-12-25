#if FileSystem
    public import ISO_21320_1

    extension ISO.`21320`.`1`.Archive.Unpacking {

        public enum Names: Sendable, Hashable {

            case detected

            case exact

            case folded
        }
    }
#endif
