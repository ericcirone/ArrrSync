import XCTest

final class HelpTests: XCTestCase {
    func testEveryTopicIsListedOnceAndHasContent() {
        let listed = HelpTopic.groups.flatMap(\.topics)
        XCTAssertEqual(Set(listed), Set(HelpTopic.allCases))
        XCTAssertEqual(listed.count, HelpTopic.allCases.count)
        for topic in HelpTopic.allCases {
            XCTAssertGreaterThan(topic.blocks.count, 2, topic.title)
            for case .related(let others) in topic.blocks { XCTAssertFalse(others.contains(topic), topic.title) }
        }
    }
    /// BRAND.md: typographic quotes and apostrophes in prose. Straight ones are fine inside `code`.
    func testProseUsesTypographicQuotesAndParses() throws {
        for topic in HelpTopic.allCases {
            for block in topic.blocks {
                let prose: [String]
                switch block {
                case .text(let s), .heading(let s), .note(let s), .action(let s, _): prose = [s]
                case .steps(let items), .bullets(let items): prose = items
                case .code, .related: prose = []
                }
                for text in prose {
                    let outsideCode = text.split(separator: "`", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 0 }.map(\.element).joined()
                    XCTAssertFalse(outsideCode.contains("'") || outsideCode.contains("\""), "\(topic.title): \(text)")
                    XCTAssertNoThrow(try AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                }
            }
        }
    }
    func testSearchFindsTopicsByContent() {
        func find(_ term: String) -> [HelpTopic] { HelpTopic.allCases.filter { $0.searchText.localizedCaseInsensitiveContains(term) } }
        XCTAssertTrue(find("known_hosts").contains(.hostKeys))
        XCTAssertTrue(find("brew install rsync").contains(.rsync))
        XCTAssertTrue(find("Upload Now").contains(.onePassword))
        XCTAssertTrue(find("IdentitiesOnly").contains(.agents))
    }
}
