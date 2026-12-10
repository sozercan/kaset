import Testing
@testable import Kaset

struct LRCParserTests {
    private func render(_ lrc: String) -> [String] {
        (LRCParser.parse(lrc)?.lines ?? []).map { "\($0.timeInMs)+\($0.duration) \($0.text)" }
    }

    @Test("Parses lines with a leading gap and durations")
    func basic() {
        #expect(self.render("[00:12.00]Line 1\n[00:15.30]Line 2") == ["0+12000 ", "12000+3300 Line 1", "15300+5000 Line 2"])
    }

    @Test("Applies offsets, repeated stamps, and clamps at zero")
    func offsets() {
        #expect(self.render("[offset:500]\n[00:10.00][00:20.00]Chorus") == ["0+9500 ", "9500+10000 Chorus", "19500+5000 Chorus"])
        #expect(self.render("[offset:500]\n[00:00.10]Early") == ["0+5000 Early"])
    }

    @Test("Strips word timing and reads three digit fractions")
    func wordsAndFractions() {
        #expect(self.render("[00:00.12]<00:00.12>Hello <00:00.45>world") == ["120+5000 Hello world"])
        #expect(self.render("[00:01.234]Line") == ["0+1234 ", "1234+5000 Line"])
    }

    @Test("Inserts a leading blank only after 300 ms")
    func leadingBlank() {
        #expect(self.render("[00:00.30]No blank") == ["300+5000 No blank"])
        #expect(self.render("[00:00.31]Blank").count == 2)
    }

    @Test("Returns nil without timed lines")
    func metadataOnly() {
        #expect(LRCParser.parse("[ar:Artist]\n[ti:Title]") == nil)
    }
}
