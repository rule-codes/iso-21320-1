extension ISO.`21320`.`1`.Archive {
    package enum Interruption<Source: Swift::Error, Destination: Swift::Error>: Swift::Error {
        case source(Source)

        case destination(Destination)

        case archive(ISO.`21320`.`1`.Archive.Error)
    }
}

extension ISO.`21320`.`1`.Archive.Failure {
    init(_ interruption: ISO.`21320`.`1`.Archive.Interruption<Source, Destination>) {
        switch interruption {
        case .source(let error): self = .source(error)
        case .destination(let error): self = .destination(error)
        case .archive(let error): self = .archive(error)
        }
    }
}
