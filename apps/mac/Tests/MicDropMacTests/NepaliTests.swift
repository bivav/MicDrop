import DictationCore
import Foundation
import Testing
@testable import MicDropMac

struct NepaliTests {
    private static let nepali = [
        ("हुन्छ", "huncha"), ("गर्छ", "garcha"), ("छ", "cha"), ("छैन", "chaina"), ("गरेर", "garera"), ("घर", "ghar"), ("घरमा", "gharma"), ("मन", "man"), ("काम", "kaam"),
        ("के छ ब्रो, कता हो?", "k cha bro, kata ho?"),
        ("आज मेरो meeting छ, पछि call गर्छु।", "aaja mero meeting cha, pachi call garchu."),
        ("म आउँदै छु, पाँच मिनेट।", "ma aaudai chu, paach minute."),
        ("तिमी के गर्दै छौ?", "timi k gardai chau?"),
        ("तपाईं कहाँ हुनुहुन्छ?", "tapai kaha hunuhuncha?"),
        ("मलाई थाहा छैन।", "malai thaha chaina."),
        ("घरमा कोही छैन, म आउन सक्दिनँ।", "gharma kohi chaina, ma aauna sakdina."),
        ("उसले मलाई भनेको थियो।", "usle malai bhaneko thiyo."),
        ("किन नआएको? काम सकिएन?", "kina naaeko? kaam sakiena?"),
        ("मिटिङ सकेर म तिमीलाई फोन गर्छु।", "meeting sakera ma timilai phone garchu."),
        ("माफ गर्नुहोस्, म ढिला भएँ।", "maaf garnuhos, ma dhila bhae."),
        ("कसरी जाने? बसमा कि ट्याक्सीमा?", "kasari jane? basma ki taxi ma?"),
        ("हामीले खाना खाइसक्यौँ।", "hamile khana khaisakyau."),
        ("साथीहरूलाई पनि भनिदेऊ।", "sathiharulai pani bhanideu."),
        ("आफ्नो ख्याल राख्नू, धन्यवाद।", "aafno khyal rakhnu, dhanyabad."),
        ("विश्वास गर, सबै कुरा मिल्छ।", "bishwas gara, sabai kura milcha."),
        ("एक छिन पर्ख, उनलाई भनिदेऊ।", "ek chin parkha, unlai bhanideu."),
        ("त्यो फिल्म एकदम राम्रो लाग्यो।", "tyo film ekdam ramro lagyo."),
        ("गर्\u{200D}यो", "garyo"), ("१० बजे आऊ है", "10 baje aau hai"),
    ]

    @Test(arguments: nepali) func theWayPeopleText(nepali: String, english: String) {
        #expect(EnglishLetters.spellOut(nepali) == english)
        #expect(!EnglishLetters.missing(in: LiveWords.shown(nepali)))
    }

    /// The same letters, but Hindi: words that look alike keep the Hindi rules.
    @Test(arguments: [
        ("देर हो गई, अब घर चलो", "der ho gayi, ab ghar chalo"), ("आज कुछ काम है", "aaj kuch kaam hai"), ("रेडियो बंद कर दो", "rediyo band kar do"),
        ("मुझे मलाई नहीं चाहिए", "mujhe malai nahi chahiye"), ("वो मेरे साथ आया था", "wo mere saath aaya tha"),
    ]) func hindiStaysHindi(hindi: String, english: String) {
        #expect(EnglishLetters.spellOut(hindi) == english)
    }

    /// Which language it is can become clear later. What is typed already stays, and no word comes twice.
    @Test func whileItIsSaid() {
        var text = LiveText()
        #expect(text.next("आज", .pause) == "aaj")
        #expect(text.next("आज घर", .pause) == " ghar")
        #expect(text.next("आज घर जान मन छैन", .talking) == " jaan man")
        #expect(text.next("आज घर जान मन छैन।", .end) == " chaina.")
        #expect(text.typed == "aaj ghar jaan man chaina.")
    }

    @Test func theAIIsToldToo() {
        #expect(MacPrompt.text().contains("Nepali stays Nepali") && MacPrompt.text().contains("ta / timi / tapai"))
        #expect(MacPrompt.text(choices: Choices(english: true)).contains("Hinglish, Nepali and every other language"))
        #expect(MacPrompt.respell.contains("Nepali") && CommandPrompt.system(words: []).contains("Nepali"))
    }

    /// A normal tap, when the AI leaves Nepali letters in its answer, twice.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MICDROP_TEST_SERVER"] != nil))
    func afterATap() async throws {
        let env = ProcessInfo.processInfo.environment, server = URL(string: env["MICDROP_TEST_SERVER"]! + "/nepali")!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("micdrop-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = HistoryStore(directory: folder), record = try history.begin(mimeType: Recorder.mimeType, rawMode: false)
        try history.appendAudio(try Data(contentsOf: URL(fileURLWithPath: env["MICDROP_TEST_AUDIO"]!)), to: record.id)
        let pipeline = MacPipeline(client: OpenAIClient(secrets: SelfTest.FakeKey(), baseURL: server), history: history,
                                   commands: CommandClient(secrets: SelfTest.FakeKey()), words: []) { Material() }
        #expect(await pipeline.process(record.id) == .type("aaja mero meeting cha, pachi call garchu."))
    }
}
