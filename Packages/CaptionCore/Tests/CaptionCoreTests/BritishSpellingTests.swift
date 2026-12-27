import XCTest
@testable import CaptionCore

/// #419: the British spelling row on Seal's own English engine. Parakeet writes American spelling; this turns it into
/// British, whole words only, case kept, never inside names or web addresses. These try to break it.
final class BritishSpellingTests: XCTestCase {
    private func gb(_ s: String) -> String { BritishSpelling.convert(s) }

    // MARK: the ticket's cases

    func testColorBecomesColour() {
        XCTAssertEqual(gb("I like this color."), "I like this colour.")
        XCTAssertEqual(gb("the colors, the colored lights, the coloring book"), "the colours, the coloured lights, the colouring book")
    }

    func testColoradoIsAWordOfItsOwnNotColorPlusAdo() {
        XCTAssertEqual(gb("We drove to Colorado."), "We drove to Colorado.")
        XCTAssertEqual(gb("colorado"), "colorado")
        XCTAssertEqual(gb("Colorado is lovely."), "Colorado is lovely.")
    }

    func testOrganizationBecomesOrganisation() {
        XCTAssertEqual(gb("the organization organized it"), "the organisation organised it")
        XCTAssertEqual(gb("organizational changes"), "organisational changes")
    }

    func testAWebAddressIsLeftAlone() {
        for s in ["see color.com", "go to www.color.org/organization", "https://example.com/color?center=1",
                  "mail color@organization.com", "#colorful", "@center", "color_organize", "colorize.io."] {
            XCTAssertEqual(gb(s), s, s)
        }
    }

    func testAllCapsStaysAllCaps() {
        XCTAssertEqual(gb("I LOVE THIS COLOR"), "I LOVE THIS COLOUR")
        XCTAssertEqual(gb("ORGANIZATION!"), "ORGANISATION!")
        XCTAssertEqual(gb("THE THEATER'S CENTER"), "THE THEATRE'S CENTRE")
    }

    func testANameLikeCenterParcsIsLeftAlone() {
        XCTAssertEqual(gb("We went to Center Parcs."), "We went to Center Parcs.")
        XCTAssertEqual(gb("Center Parcs was fun."), "Center Parcs was fun.", "a name at the start of a sentence")
        XCTAssertEqual(gb("See you at the Lincoln Center tonight."), "See you at the Lincoln Center tonight.")
        XCTAssertEqual(gb("Happy Labor Day."), "Happy Labor Day.")
        XCTAssertEqual(gb("He loves Gray's Anatomy."), "He loves Gray's Anatomy.")
        XCTAssertEqual(gb("Ask Mr. Gray about it."), "Ask Mr. Gray about it.", "a title's full stop doesn't end the sentence")
        XCTAssertEqual(gb("Dr. Honor said so."), "Dr. Honor said so.")
        XCTAssertEqual(gb("the U.S. Center for something"), "the U.S. Center for something")
        XCTAssertEqual(gb("I'm here. Gray skies again."), "I'm here. Grey skies again.", "a real sentence end still counts")
    }

    // MARK: case

    func testACapitalisedWordAtTheStartOfASentenceIsConverted() {
        XCTAssertEqual(gb("Color matters. Honor too! Favorite? Center."), "Colour matters. Honour too! Favourite? Centre.")
        XCTAssertEqual(gb("“Color,” she said."), "“Colour,” she said.")
    }

    func testIDoesNotMakeTheWordBeforeItAName() {
        XCTAssertEqual(gb("Color I like."), "Colour I like.")
        XCTAssertEqual(gb("Neighbors I'm fond of."), "Neighbours I'm fond of.")
    }

    func testMixedCaseIsABrandAndIsLeftAlone() {
        for s in ["ColorSync", "iColor", "the CoLoR", "McCenter"] { XCTAssertEqual(gb(s), s, s) }
    }

    // MARK: whole words only

    func testOnlyWholeWordsChange() {
        for s in ["colorcolor", "discolorizer", "error", "doctor", "mirror", "major", "actor", "size", "prize", "seize",
                  "capsize", "honorary", "humorous", "laborious", "vigorous", "rigorous", "meter", "license", "program",
                  "analysis", "defensive", "offensive", "cancellation", "paralleled"] {
            XCTAssertEqual(gb(s), s, s)
        }
    }

    func testPunctuationAroundAWordIsKept() {
        XCTAssertEqual(gb("(color)"), "(colour)")
        XCTAssertEqual(gb("[center]."), "[centre].")
        XCTAssertEqual(gb("color..."), "colour...")
        XCTAssertEqual(gb("color…"), "colour…")
        XCTAssertEqual(gb("'favorite'"), "'favourite'")
    }

    func testPossessivesAndHyphenatedWords() {
        XCTAssertEqual(gb("my neighbor's dog and the neighbors' cars"), "my neighbour's dog and the neighbours' cars")
        XCTAssertEqual(gb("my neighbor’s dog"), "my neighbour’s dog")
        XCTAssertEqual(gb("color-blind, well-organized, self-centered"), "colour-blind, well-organised, self-centred")
        XCTAssertEqual(gb("color—center"), "colour—centre")
    }

    func testWordsInOtherAlphabetsAndAccentsAreUntouched() {
        for s in ["café colór", "цвет", "צבע", "色", "naïve", "color2", "2color", "10:30"] { XCTAssertEqual(gb(s), s, s) }
    }

    func testSpacingAndLineBreaksAreKeptExactly() {
        XCTAssertEqual(gb("  color \n\tcenter  "), "  colour \n\tcentre  ")
        XCTAssertEqual(gb(""), "")
        XCTAssertEqual(gb("   "), "   ")
    }

    func testConvertingTwiceChangesNothingMore() {
        let once = gb("The color of the theater center: organized, analyzed, traveled.")
        XCTAssertEqual(gb(once), once)
        XCTAssertEqual(once, "The colour of the theatre centre: organised, analysed, travelled.")
    }

    // MARK: the word families

    func testTheWordFamilies() {
        let pairs = [
            ("favorite flavors", "favourite flavours"), ("honorable behavior", "honourable behaviour"),
            ("a humorless neighborhood", "a humourless neighbourhood"), ("unfavorable rumors", "unfavourable rumours"),
            ("recognize, recognizable, apologizing", "recognise, recognisable, apologising"),
            ("analyze, analyzed, paralyzing", "analyse, analysed, paralysing"),
            ("the theater, ten kilometers, two liters", "the theatre, ten kilometres, two litres"),
            ("centered, centering, centerpiece", "centred, centring, centrepiece"),
            ("defense and offense", "defence and offence"), ("the catalog, a dialog", "the catalogue, a dialogue"),
            ("traveled, traveling, traveler, canceled, labeled, modeling", "travelled, travelling, traveller, cancelled, labelled, modelling"),
            ("jewelry, marvelous, counselor", "jewellery, marvellous, counsellor"),
            ("enrollment, fulfill, skillful, installment", "enrolment, fulfil, skilful, instalment"),
            ("gray skies, aluminum foil, skeptical, cozy pajamas", "grey skies, aluminium foil, sceptical, cosy pyjamas"),
            ("a mustache, a maneuver, maneuvering", "a moustache, a manoeuvre, manoeuvring"),
        ]
        for (us, uk) in pairs { XCTAssertEqual(gb(us), uk, us) }
    }

    // MARK: a recognised piece (Parakeet's words and text agree)

    func testAPieceKeepsItsWordsAndTimesAndTheyMatchTheText() {
        let words = ["Center", "Parcs", "has", "a", "color", "theater."]
        let piece = RecognizedPiece(text: words.joined(separator: " "), isFinal: true,
                                    words: words.enumerated().map { RecognizedWord(text: $1, range: Double($0)...Double($0) + 0.5) })
        let out = piece.inBritishSpelling()
        XCTAssertEqual(out.text, "Center Parcs has a colour theatre.")
        XCTAssertEqual(out.words.map(\.text), ["Center", "Parcs", "has", "a", "colour", "theatre."])
        XCTAssertEqual(out.words.map(\.range), piece.words.map(\.range))
        XCTAssertEqual(out.isFinal, true)
        XCTAssertEqual(out.start, piece.start)
        XCTAssertEqual(out.end, piece.end)
    }

    // MARK: which caption languages get it

    func testOnlyTheBritishSpellingRowGetsIt() {
        for id in ["en-GB", "en-AU", "en-IE", "en-NZ", "en-IN", "en-ZA", "en-SG", "en_GB"] {
            XCTAssertTrue(BritishSpelling.applies(to: Locale(identifier: id)), id)
        }
        for id in ["en-US", "en-CA", "en", "en-DE", "fr-FR", "es-ES", "pt-PT", "zh-HK", "cy-GB", "ga-IE"] {
            XCTAssertFalse(BritishSpelling.applies(to: Locale(identifier: id)), id)
        }
    }
}
