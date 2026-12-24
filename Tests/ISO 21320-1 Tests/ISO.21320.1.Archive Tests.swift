import ISO_21320_1
import Testing

@Suite
struct `ISO.21320.1.Archive Tests` {
    @Test
    func `An empty archive is its end record`() {
        let bytes = ISO.`21320`.`1`.Archive().finalize()

        #expect(bytes.count == 22)
    }
}
