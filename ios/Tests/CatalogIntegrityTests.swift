import XCTest
import UIKit
import ImageIO
import Messages
import UniformTypeIdentifiers

final class CatalogIntegrityTests: XCTestCase {
    func testKlipyDecodesProviderPagingAndPreservesDeliveryURLs() throws {
        let data = Data(#"{"result":true,"data":{"has_next":true,"data":[{"id":6914457558367152,"slug":"hello","type":"gif","title":"Hello","file":{"sm":{"gif":{"url":"https://static.klipy.com/preview.gif?delivery=keep"}},"hd":{"gif":{"url":"https://static.klipy.com/full.gif?delivery=keep"}}}}]}}"#.utf8)
        let page = try JSONDecoder().decode(KlipyPage.self, from: data)
        XCTAssertTrue(page.hasNext)
        XCTAssertEqual(page.items.first?.id, "6914457558367152")
        XCTAssertEqual(page.items.first?.tinyPreviewURL.absoluteString, "https://static.klipy.com/preview.gif?delivery=keep")
        XCTAssertEqual(page.items.first?.tinyGIFURL.absoluteString, "https://static.klipy.com/full.gif?delivery=keep")
        XCTAssertThrowsError(try JSONDecoder().decode(KlipyPage.self, from: Data(#"{"result":false,"data":{"has_next":false,"data":[]}}"#.utf8)))
    }

    func testKlipyInternalTestingDoesNotRepresentProductionApproval() {
        XCTAssertFalse(KlipyService.mediaProcessingEnabled(approved: false, internalTesting: false))
        XCTAssertFalse(KlipyService.mediaProcessingEnabled(approved: false, internalTesting: true))
        XCTAssertTrue(KlipyService.mediaProcessingEnabled(approved: true, internalTesting: false))
        XCTAssertFalse(KlipyService.mediaProcessingEnabled(approved: false, internalTesting: false, reviewPending: true))
        XCTAssertFalse(KlipyService.mediaProcessingEnabled(approved: false, internalTesting: true, reviewPending: true))
        XCTAssertTrue(KlipyService.mediaProcessingEnabled(approved: true, internalTesting: false, reviewPending: true))
        XCTAssertTrue(KlipyService.mediaProcessingEnabled(approved: true, internalTesting: true, reviewPending: false))
    }

    func testKlipyDoesNotProcessMediaBeforeApproval() async throws {
        XCTAssertFalse(KlipyService.isMediaProcessingApproved)
        let data = Data(#"{"id":"1","slug":"hello","file":{"hd":{"gif":{"url":"https://static.klipy.com/full.gif"}}}}"#.utf8)
        let gif = try JSONDecoder().decode(KlipyGIF.self, from: data)
        do {
            _ = try await KlipyService.localGIFURL(for: gif)
            XCTFail("Unapproved media processing must not start a download")
        } catch KlipyServiceError.sharingUnavailable {
            // Expected: the approval gate rejects before making a network request.
        }
        let reviewOnly = KlipyService.mediaProcessingEnabled(
            approved: false,
            internalTesting: false,
            reviewPending: true
        )
        do {
            _ = try await KlipyService.localGIFURL(for: gif, processingEnabled: reviewOnly)
            XCTFail("Review-pending alone must not start an unapproved download")
        } catch KlipyServiceError.sharingUnavailable {
            // Expected: review-pending metadata never unlocks media processing.
        }
        let internalOnly = KlipyService.mediaProcessingEnabled(
            approved: false,
            internalTesting: true,
            reviewPending: false
        )
        do {
            _ = try await KlipyService.localGIFURL(for: gif, processingEnabled: internalOnly)
            XCTFail("Internal-testing alone must not start an unapproved download")
        } catch KlipyServiceError.sharingUnavailable {
            // Expected: internal-testing metadata never unlocks media processing.
        }
    }

    func testKlipyRequestPreservesSearchAndUsesProviderPageNumbers() throws {
        let url = KlipyService.requestURL(apiKey: "test-key", query: " hello & bye! ", limit: 24, page: 2)
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(url.path, "/api/v1/test-key/gifs/search")
        XCTAssertEqual(query.first { $0.name == "q" }?.value, " hello & bye! ")
        XCTAssertEqual(query.first { $0.name == "page" }?.value, "2")
        XCTAssertEqual(query.first { $0.name == "content_filter" }?.value, "high")
    }

    func testStarterCatalogHasExactlyEightUniqueOwnedReactions() {
        XCTAssertEqual(ReactionCatalog.all.count, 8)
        XCTAssertEqual(Set(ReactionCatalog.all.map(\.id)).count, 8)
        XCTAssertEqual(ReactionCatalog.all.map(\.id), ["lol", "nope", "omg", "brb", "perfect", "yes", "yikes", "tiny-clap"])
    }

    func testStarterReactionDescriptionsAndFilenamesUseTheReactionName() {
        XCTAssertEqual(Reaction.tinyClap.localizedDescription, "#tiny-gifs tiny clap reaction")
        XCTAssertEqual(Reaction.tinyClap.pngFilename, "tiny-clap.png")
        XCTAssertEqual(Reaction.tinyClap.gifFilename, "tiny-clap.gif")
    }

    func testTinyGIFAssetsMeetCompactBudgetAndDimensions() throws {
        let bundle = Bundle(for: type(of: self))
        for reaction in ReactionCatalog.all {
            let png = try XCTUnwrap(bundle.url(forResource: reaction.rawValue, withExtension: "png"), "Missing PNG for \(reaction.id)")
            let gif = try XCTUnwrap(bundle.url(forResource: reaction.rawValue, withExtension: "gif"), "Missing GIF for \(reaction.id)")
            XCTAssertLessThan(try dataSize(png), 500_000, "\(reaction.id) PNG exceeds compact-media budget")
            XCTAssertLessThan(try dataSize(gif), 500_000, "\(reaction.id) GIF exceeds compact-media budget")
            let image = try XCTUnwrap(UIImage(contentsOfFile: png.path), "Unable to decode \(reaction.id)")
            XCTAssertEqual(image.size.width, 300, accuracy: 0.1)
            XCTAssertEqual(image.size.height, 300, accuracy: 0.1)
        }
    }

    func testKeyboardCopyDecisionKeepsTypingUsefulWithoutFullAccess() {
        XCTAssertEqual(KeyboardReactionAction.selecting(.lol, hasFullAccess: false), .explainFullAccess)
        XCTAssertEqual(KeyboardReactionAction.selecting(.tinyClap, hasFullAccess: true), .copyLocalGIF(.tinyClap))
    }

    func testKeyboardSearchGenerationRejectsAnOlderResponse() {
        var searches = KeyboardSearchGeneration()
        let firstSearch = searches.begin()
        let secondSearch = searches.begin()

        XCTAssertFalse(searches.isCurrent(firstSearch))
        XCTAssertTrue(searches.isCurrent(secondSearch))
    }

    func testKeyboardLayersProvideBasicTypingCharacters() {
        XCTAssertEqual(KeyboardLayer.letters.next, .numbers)
        XCTAssertEqual(KeyboardLayer.numbers.next, .symbols)
        XCTAssertEqual(KeyboardLayer.symbols.next, .letters)

        XCTAssertEqual(KeyboardLayout.rows(for: .letters).count, 3)
        XCTAssertEqual(KeyboardLayout.rows(for: .numbers).count, 3)
        XCTAssertEqual(KeyboardLayout.rows(for: .symbols).count, 3)
        XCTAssertTrue(KeyboardLayout.rows(for: .numbers).joined().contains("1"))
        XCTAssertTrue(KeyboardLayout.rows(for: .symbols).joined().contains("?"))
        XCTAssertEqual(KeyboardLayout.character(for: "a", layer: .letters, shifted: false), "a")
        XCTAssertEqual(KeyboardLayout.character(for: "a", layer: .letters, shifted: true), "A")
        XCTAssertEqual(KeyboardLayout.character(for: "1", layer: .numbers, shifted: true), "1")
        XCTAssertEqual(KeyboardLayer.letters.switchKeyTitle, "123")
        XCTAssertEqual(KeyboardLayer.symbols.switchKeyTitle, "ABC")
    }

    @MainActor
    func testKeyboardContentFitsCompactAndRegularKeyboardHeights() throws {
        for width in [402.0, 320.0] {
            for height in [291.0, 261.0, 260.0, 259.0, 240.0, 216.0, 197.0] {
                let controller = makeKeyboard(height: height, width: width)
                controller.fullAccessProvider = { true }
                controller.viewWillAppear(false)

                let root = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UIStackView }.first)
                let visibleRows = root.arrangedSubviews.filter { !$0.isHidden }
                let contentBottom = visibleRows.map(\.frame.maxY).max() ?? 0
                XCTAssertEqual(visibleRows.count, 5, "All five rows must stay visible at \(height)x\(width)")
                XCTAssertLessThanOrEqual(
                    contentBottom, root.bounds.maxY + 0.5,
                    "Keyboard rows must fit at height \(height), width \(width)"
                )
                let compact = height < 260
                XCTAssertGreaterThanOrEqual(visibleRows[0].frame.height, 16.5, "Header must not compress at \(height)")
                XCTAssertGreaterThanOrEqual(visibleRows[1].frame.height, compact ? 26 : 32, "Search row at \(height)")
                XCTAssertGreaterThanOrEqual(visibleRows[2].frame.height, compact ? 30 : 40, "GIF strip at \(height)")
                XCTAssertGreaterThanOrEqual(visibleRows[3].frame.height, compact ? 82 : 104, "Character rows at \(height)")
                XCTAssertGreaterThanOrEqual(visibleRows[4].frame.height, compact ? 26 : 32, "Command row at \(height)")
            }
        }
    }

    @MainActor
    func testKeyboardCompactLayoutKeepsSearchStripTypingAndGlobeAt197pt() throws {
        let controller = makeKeyboard(height: 197, width: 402)
        controller.fullAccessProvider = { true }
        controller.viewWillAppear(false)

        let searchRow = try XCTUnwrap(viewWithIdentifier("tiny-gifs.keyboard.search", in: controller.view)?.superview)
        let strip = try XCTUnwrap(viewWithIdentifier("tiny-gifs.keyboard.strip", in: controller.view) as? UIStackView)
        let characterRows = try XCTUnwrap(viewWithIdentifier("tiny-gifs.keyboard.keys", in: controller.view) as? UIStackView)
        let commandRow = try XCTUnwrap(viewWithIdentifier("tiny-gifs.keyboard.commands", in: controller.view) as? UIStackView)
        let root = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UIStackView }.first)

        XCTAssertFalse(searchRow.isHidden)
        XCTAssertFalse(strip.isHidden)
        XCTAssertEqual(strip.arrangedSubviews.count, 8, "Starter reactions remain reachable")
        XCTAssertEqual(characterRows.arrangedSubviews.count, 3)
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "q" })
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "Next keyboard" })
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "Return" })
        XCTAssertLessThanOrEqual(
            commandRow.frame.maxY, root.bounds.maxY + 0.5,
            "Command row stays within the compact keyboard"
        )
    }

    @MainActor
    func testKeyboardCompactTypographyAndGlobeSurviveLayerSwitchingAt197pt() throws {
        let controller = makeKeyboard(height: 197, width: 402)
        controller.fullAccessProvider = { true }
        controller.viewWillAppear(false)
        let layerButton = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.layer", in: controller.view) as? UIButton
        )
        let root = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UIStackView }.first)

        layerButton.sendActions(for: .touchUpInside)
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "1" })
        controller.view.layoutIfNeeded()
        XCTAssertLessThanOrEqual(
            root.arrangedSubviews.map(\.frame.maxY).max() ?? 0,
            root.bounds.maxY + 0.5,
            "Number layer must fit at 197 pt"
        )
        layerButton.sendActions(for: .touchUpInside)
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "?" })
        layerButton.sendActions(for: .touchUpInside)
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "q" })
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "Next keyboard" })
    }

    @MainActor
    func testKeyboardFullAccessOffKeepsTypingAndBlocksCopyAt197pt() throws {
        UIPasteboard.general.items = []
        let controller = makeKeyboard(height: 197, width: 402)
        controller.fullAccessProvider = { false }
        controller.isConfiguredProvider = { true }
        controller.viewWillAppear(false)

        let status = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.status", in: controller.view) as? UILabel
        )
        XCTAssertEqual(status.text, "Typing stays local")
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "q" })
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "Next keyboard" })

        let strip = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.strip", in: controller.view) as? UIStackView
        )
        let starter = try XCTUnwrap(strip.arrangedSubviews.first as? UIButton)
        starter.sendActions(for: .touchUpInside)
        XCTAssertEqual(status.text, "Turn on Full Access. Typing stays local.")
        XCTAssertNil(UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif"))

        let searchButton = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.searchButton", in: controller.view) as? UIButton
        )
        searchButton.sendActions(for: .touchUpInside)
        XCTAssertEqual(status.text, "Turn on Full Access. Typing stays local.")
    }

    @MainActor
    func testKeyboardFullAccessToggleUpdatesStatusAt197pt() throws {
        let controller = makeKeyboard(height: 197, width: 402)
        var granted = false
        controller.fullAccessProvider = { granted }
        controller.viewWillAppear(false)
        let status = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.status", in: controller.view) as? UILabel
        )
        XCTAssertEqual(status.text, "Typing stays local")

        granted = true
        controller.viewWillAppear(false)
        XCTAssertEqual(status.text, "Search KLIPY or tap a starter")
        XCTAssertNotNil(allButtons(in: controller.view).first { $0.accessibilityLabel == "Next keyboard" })

        granted = false
        controller.viewWillAppear(false)
        XCTAssertEqual(status.text, "Typing stays local")
    }

    @MainActor
    func testKeyboardFullAccessOnShowsFixtureResultsAndCopiesAt197pt() async throws {
        UIPasteboard.general.items = []
        let controller = makeKeyboard(height: 197, width: 402)
        controller.fullAccessProvider = { true }
        controller.isConfiguredProvider = { true }
        controller.mediaProcessingEnabledProvider = { true }
        controller.searchPageLoader = { _ in
            try self.klipyPage(ids: ["1", "2", "3", "4", "5", "6", "7", "8"], hasNext: false)
        }
        controller.viewWillAppear(false)

        let status = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.status", in: controller.view) as? UILabel
        )
        let strip = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.strip", in: controller.view) as? UIStackView
        )
        let root = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UIStackView }.first)
        XCTAssertEqual(status.text, "Search KLIPY or tap a starter")

        // Starter copy with Full Access on.
        let starter = try XCTUnwrap(strip.arrangedSubviews.first as? UIButton)
        starter.sendActions(for: .touchUpInside)
        await waitUntil(timeout: 6) {
            UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif") != nil
                && status.text?.hasPrefix("Copied") == true
        }
        XCTAssertNotNil(UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif"))
        XCTAssertEqual(status.text, "Copied — paste in the conversation ✓")

        // Fixture KLIPY results in the strip at 197 pt.
        UIPasteboard.general.items = []
        let searchField = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.search", in: controller.view) as? UITextField
        )
        searchField.text = "cat"
        let searchButton = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.searchButton", in: controller.view) as? UIButton
        )
        searchButton.sendActions(for: .touchUpInside)
        await waitUntil { strip.arrangedSubviews.count == 8 && strip.arrangedSubviews.first?.accessibilityLabel == "Title 1" }
        XCTAssertEqual(strip.arrangedSubviews.count, 8)
        XCTAssertEqual(strip.arrangedSubviews.first?.accessibilityLabel, "Title 1")
        XCTAssertEqual(status.text, "Powered By KLIPY — tap to copy")
        controller.view.layoutIfNeeded()
        XCTAssertLessThanOrEqual(
            root.arrangedSubviews.map(\.frame.maxY).max() ?? 0,
            root.bounds.maxY + 0.5,
            "Fixture results must still fit at 197 pt"
        )

        // Copy a fixture KLIPY result.
        let source = try animatedGIF(frameCount: 2)
        controller.klipySourceURLProvider = { _ in source }
        let resultButton = try XCTUnwrap(strip.arrangedSubviews.first as? UIButton)
        resultButton.sendActions(for: .touchUpInside)
        await waitUntil(timeout: 6) {
            UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif") != nil
                && status.text?.hasPrefix("Copied") == true
        }
        XCTAssertNotNil(UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif"))
        XCTAssertEqual(status.text, "Copied — paste in the conversation ✓")
    }

    @MainActor
    func testKeyboardStatusTextFitsAt197ptAcrossWidths() async throws {
        for width in [402.0, 390.0, 375.0] {
            UIPasteboard.general.items = []
            let controller = makeKeyboard(height: 197, width: width)
            controller.fullAccessProvider = { false }
            controller.isConfiguredProvider = { true }
            controller.viewWillAppear(false)

            let status = try XCTUnwrap(
                viewWithIdentifier("tiny-gifs.keyboard.status", in: controller.view) as? UILabel
            )
            for string in KeyboardStatus.all {
                status.text = string
                controller.view.layoutIfNeeded()
                assertStatusFits(status, context: "all-\(width)-\(string)")
            }
            let searchButton = try XCTUnwrap(
                viewWithIdentifier("tiny-gifs.keyboard.searchButton", in: controller.view) as? UIButton
            )
            let strip = try XCTUnwrap(
                viewWithIdentifier("tiny-gifs.keyboard.strip", in: controller.view) as? UIStackView
            )

            searchButton.sendActions(for: .touchUpInside)
            controller.view.layoutIfNeeded()
            assertStatusFits(status, context: "search-denied-\(width)")

            if let starter = strip.arrangedSubviews.first as? UIButton {
                starter.sendActions(for: .touchUpInside)
                controller.view.layoutIfNeeded()
                assertStatusFits(status, context: "copy-denied-\(width)")
            }
        }

        UIPasteboard.general.items = []
        let controller = makeKeyboard(height: 197, width: 402)
        controller.fullAccessProvider = { true }
        controller.isConfiguredProvider = { true }
        controller.mediaProcessingEnabledProvider = { true }
        controller.searchPageLoader = { _ in
            try self.klipyPage(ids: ["1", "2", "3", "4", "5", "6", "7", "8"], hasNext: false)
        }
        controller.viewWillAppear(false)
        let status = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.status", in: controller.view) as? UILabel
        )
        let searchField = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.search", in: controller.view) as? UITextField
        )
        let searchButton = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.searchButton", in: controller.view) as? UIButton
        )
        searchField.text = "cat"
        searchButton.sendActions(for: .touchUpInside)
        await waitUntil { status.text == "Powered By KLIPY — tap to copy" }
        controller.view.layoutIfNeeded()
        assertStatusFits(status, context: "search-results-402")

        let strip = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.strip", in: controller.view) as? UIStackView
        )
        let source = try animatedGIF(frameCount: 2)
        controller.klipySourceURLProvider = { _ in source }
        let resultButton = try XCTUnwrap(strip.arrangedSubviews.first as? UIButton)
        resultButton.sendActions(for: .touchUpInside)
        await waitUntil(timeout: 6) {
            UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif") != nil
                && status.text?.hasPrefix("Copied") == true
        }
        controller.view.layoutIfNeeded()
        assertStatusFits(status, context: "copied-402")
    }

    @MainActor
    func testKeyboardMediaGateBlocksKlipyCopyButKeepsOwnedStarterCopyAt197pt() async throws {
        UIPasteboard.general.items = []
        let controller = makeKeyboard(height: 197, width: 402)
        controller.fullAccessProvider = { true }
        controller.isConfiguredProvider = { true }
        controller.mediaProcessingEnabledProvider = { false }
        controller.searchPageLoader = { _ in
            try self.klipyPage(ids: ["1"], hasNext: false)
        }
        controller.viewWillAppear(false)
        let status = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.status", in: controller.view) as? UILabel
        )
        let strip = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.strip", in: controller.view) as? UIStackView
        )

        // Owned starter fixtures remain usable without provider media approval.
        let starter = try XCTUnwrap(strip.arrangedSubviews.first as? UIButton)
        starter.sendActions(for: .touchUpInside)
        await waitUntil(timeout: 6) {
            UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif") != nil
                && status.text == KeyboardStatus.copied
        }
        XCTAssertNotNil(UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif"))

        // KLIPY result copy is blocked before download or cache use.
        UIPasteboard.general.items = []
        let searchField = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.search", in: controller.view) as? UITextField
        )
        let searchButton = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.keyboard.searchButton", in: controller.view) as? UIButton
        )
        searchField.text = "cat"
        searchButton.sendActions(for: .touchUpInside)
        await waitUntil { status.text == KeyboardStatus.results }
        let result = try XCTUnwrap(strip.arrangedSubviews.first as? UIButton)
        result.sendActions(for: .touchUpInside)
        XCTAssertEqual(status.text, KeyboardStatus.sharingUnavailable)
        XCTAssertNil(UIPasteboard.general.data(forPasteboardType: "com.compuserve.gif"))
    }

    @MainActor
    func testMessagesSendRefusesKlipyWhenMediaProcessingNotApproved() throws {
        let controller = MessagesViewController()
        controller.mediaProcessingEnabledProvider = { false }
        controller.loadViewIfNeeded()
        let data = Data(#"{"id":"1","slug":"hello","file":{"hd":{"gif":{"url":"https://invalid.invalid/full.gif"}}}}"#.utf8)
        let gif = try JSONDecoder().decode(KlipyGIF.self, from: data)
        let item = GIFPickerItem(
            id: "1",
            title: "Hello",
            url: try XCTUnwrap(URL(string: "https://invalid.invalid/preview.gif")),
            gif: gif
        )
        controller.send(item)
        let status = try XCTUnwrap(
            viewWithIdentifier("tiny-gifs.status", in: controller.view) as? UILabel
        )
        XCTAssertEqual(status.text, "GIF sharing is not available yet")
    }

    @MainActor
    private func assertStatusFits(_ status: UILabel, context: String) {
        let text = status.text ?? ""
        let font = status.font ?? .systemFont(ofSize: 11, weight: .semibold)
        let needed = (text as NSString).size(withAttributes: [.font: font]).width
        let minimumLegibleScale = 0.88
        let minimumNeeded = needed * minimumLegibleScale
        XCTAssertLessThanOrEqual(
            minimumNeeded, status.bounds.width + 0.5,
            "Status would shrink or truncate at \(context): \(text)"
        )
    }

    func testMessagesDrawerRequestsExpandedPresentationWithoutAPartialRowLimit() {
        XCTAssertEqual(TinyGIFDrawerLayout.presentationStyle, .expanded)
    }

    func testMessagesDrawerDismissesToTheKeyboardAfterASuccessfulGIFSend() {
        XCTAssertTrue(TinyGIFDrawerLayout.shouldDismissToKeyboardAfterSend(succeeded: true))
        XCTAssertFalse(TinyGIFDrawerLayout.shouldDismissToKeyboardAfterSend(succeeded: false))
    }

    func testMessagesDrawerPreventsDuplicateSendsAndAllowsRetryAfterFailure() {
        var sendState = TinyGIFSendState()

        XCTAssertTrue(sendState.begin())
        XCTAssertFalse(sendState.begin())

        sendState.finish()
        XCTAssertTrue(sendState.begin())
    }

    func testMessagesRequestGenerationRejectsAnOlderPage() {
        var requests = TinyGIFRequestGeneration()
        let trendingPage = requests.begin()
        let searchPage = requests.begin()

        XCTAssertFalse(requests.isCurrent(trendingPage))
        XCTAssertTrue(requests.isCurrent(searchPage))
    }

    func testMessagesPagingRequestsEachProviderPageOnceInOrder() throws {
        var paging = TinyGIFPaging()
        var requested: [String] = []
        for _ in 0..<3 {
            let url = KlipyService.requestURL(apiKey: "test-key", query: nil, limit: 24, page: paging.nextPage)
            let page = try XCTUnwrap(
                URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "page" }?.value
            )
            requested.append(page)
            paging.advance()
        }
        XCTAssertEqual(requested, ["1", "2", "3"], "The drawer must not request provider page 1 twice")
        paging.reset()
        XCTAssertEqual(paging.nextPage, 1, "A new search or retry must start again at provider page 1")
    }

    func testKeyboardEmptySearchSubmissionCancelsAnOlderSearch() {
        var session = KeyboardSearchSession()
        let cat = session.submit("cat")
        XCTAssertNotNil(cat)
        XCTAssertTrue(session.isCurrent(cat!))

        let empty = session.submit("   ")
        XCTAssertNil(empty)
        XCTAssertFalse(session.isCurrent(cat!), "A cleared query must not let the older search replace the strip")

        let dog = session.submit("dog")
        XCTAssertNotNil(dog)
        XCTAssertTrue(session.isCurrent(dog!))
        XCTAssertFalse(session.isCurrent(cat!))
    }

    func testKeyboardCopyGenerationKeepsOnlyTheLatestSelection() {
        var copies = KeyboardCopyGeneration()
        let first = copies.begin()
        let second = copies.begin()

        XCTAssertFalse(copies.isCurrent(first), "A slower earlier copy must not overwrite the pasteboard")
        XCTAssertTrue(copies.isCurrent(second))
    }

    func testKeyboardExtensionShipsStarterPreviewPNGs() throws {
        let appBundleURL = Bundle(for: type(of: self)).bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let keyboardBundleURL = appBundleURL.appendingPathComponent("PlugIns/TinyGIFsKeyboard.appex")
        let keyboardBundle = try XCTUnwrap(Bundle(url: keyboardBundleURL))
        for reaction in ReactionCatalog.all {
            XCTAssertNotNil(
                keyboardBundle.url(forResource: reaction.rawValue, withExtension: "png"),
                "Keyboard extension must ship \(reaction.id).png for its starter tiles"
            )
        }
    }

    func testMessagesDrawerDoesNotClaimSentWhenMessagesOnlyStagesTheGIF() {
        XCTAssertEqual(TinyGIFDrawerLayout.readyStatusMessage, "Tap a GIF, then tap Send")
        XCTAssertFalse(TinyGIFDrawerLayout.readyStatusMessage.localizedCaseInsensitiveContains("sent"))
        XCTAssertEqual(TinyGIFDrawerLayout.addedStatusMessage, "GIF added. Tap Send")
        XCTAssertFalse(TinyGIFDrawerLayout.addedStatusMessage.localizedCaseInsensitiveContains("sent"))
    }

    func testMessagesPickerAccessibilityDoesNotDuplicateGIF() {
        XCTAssertEqual(TinyGIFPickerAccessibility.sendLabel(forTitle: "KLIPY GIF"), "Send KLIPY GIF")
        XCTAssertEqual(TinyGIFPickerAccessibility.sendLabel(forTitle: "Hello"), "Send Hello GIF")
        XCTAssertEqual(TinyGIFPickerAccessibility.sendLabel(forTitle: "Dance GIF"), "Send Dance GIF")
        XCTAssertEqual(TinyGIFPickerAccessibility.sendLabel(forTitle: "   "), "Send KLIPY GIF")
    }

    @MainActor
    func testStubbedConversationSendIsRejectedAfterConversationChanges() async throws {
        let stickerURL = try animatedGIF(frameCount: 1)
        defer { try? FileManager.default.removeItem(at: stickerURL) }
        let original = StubTinyGIFConversation(key: "chat-a")
        let current = StubTinyGIFConversation(key: "chat-b")

        do {
            try await TinyGIFMessageSender.send(
                stickerURL: stickerURL,
                localizedDescription: "Example GIF",
                conversation: original,
                currentConversation: { current },
                isCancelled: { false }
            )
            XCTFail("A delayed send for another conversation must not reach Messages")
        } catch let error as TinyGIFSendError {
            XCTAssertEqual(error, .conversationChanged)
        }
        XCTAssertEqual(original.sendCount, 0)
        XCTAssertEqual(current.sendCount, 0)
    }

    @MainActor
    func testStubbedConversationSendIsRejectedWhenCancelled() async throws {
        let stickerURL = try animatedGIF(frameCount: 1)
        defer { try? FileManager.default.removeItem(at: stickerURL) }
        let original = StubTinyGIFConversation(key: "chat-a")

        do {
            try await TinyGIFMessageSender.send(
                stickerURL: stickerURL,
                localizedDescription: "Example GIF",
                conversation: original,
                currentConversation: { original },
                isCancelled: { true }
            )
            XCTFail("A cancelled send must not reach Messages")
        } catch is CancellationError {
            // Expected.
        }
        XCTAssertEqual(original.sendCount, 0)
    }

    @MainActor
    func testStubbedConversationSendRunsWhenConversationIsStillActive() async throws {
        let stickerURL = try animatedGIF(frameCount: 1)
        defer { try? FileManager.default.removeItem(at: stickerURL) }
        let original = StubTinyGIFConversation(key: "chat-a")

        try await TinyGIFMessageSender.send(
            stickerURL: stickerURL,
            localizedDescription: "Example GIF",
            conversation: original,
            currentConversation: { original },
            isCancelled: { false }
        )
        XCTAssertEqual(original.sendCount, 1)
        XCTAssertEqual(original.sentSticker?.imageFileURL, stickerURL)
    }

    @MainActor
    func testMessagesPickerShowsRetryAfterOfflineFailureAndRecovers() async throws {
        let controller = TinyGIFPickerViewController()
        controller.isConfigured = { true }
        var attempts = 0
        controller.loadPage = { _, _, _ in
            attempts += 1
            if attempts == 1 { throw KlipyServiceError.unavailable }
            return try self.klipyPage(ids: ["1"], hasNext: false)
        }
        var statuses: [String] = []
        var retryStates: [Bool] = []
        controller.onStatusChange = { statuses.append($0) }
        controller.onRetryAvailabilityChange = { retryStates.append($0) }
        controller.loadViewIfNeeded()

        controller.loadTrending()
        await waitUntil { controller.isRetryAvailable }
        XCTAssertTrue(controller.isRetryAvailable)
        XCTAssertTrue(controller.items.isEmpty)
        XCTAssertEqual(statuses.last, "KLIPY is unavailable — try again")
        XCTAssertEqual(retryStates.last, true)
        XCTAssertEqual(attempts, 1)

        controller.retry()
        await waitUntil { controller.items.count == 1 }
        XCTAssertEqual(controller.items.count, 1)
        XCTAssertFalse(controller.isRetryAvailable)
        XCTAssertEqual(retryStates.last, false)
        XCTAssertEqual(statuses.last, TinyGIFDrawerLayout.readyStatusMessage)
        XCTAssertEqual(attempts, 2)
    }

    @MainActor
    func testMessagesRetryKeepsTheFailedSearchQuery() async throws {
        let controller = TinyGIFPickerViewController()
        controller.isConfigured = { true }
        var queries: [String?] = []
        var attempts = 0
        controller.loadPage = { query, _, _ in
            attempts += 1
            queries.append(query)
            if attempts == 1 { throw KlipyServiceError.unavailable }
            return try self.klipyPage(ids: ["9"], hasNext: false)
        }
        controller.loadViewIfNeeded()

        controller.search("cat")
        await waitUntil { controller.isRetryAvailable }
        controller.retryIfNeeded()
        await waitUntil { controller.items.count == 1 }

        XCTAssertEqual(queries, ["cat", "cat"])
        XCTAssertEqual(controller.items.first?.title, "Title 9")
        XCTAssertFalse(controller.isRetryAvailable)
    }

    @MainActor
    func testKeyboardAttributionFitsWithoutTruncationAtCompactHeight() throws {
        for width in [390.0, 320.0] {
            let controller = KeyboardViewController()
            controller.loadViewIfNeeded()
            controller.view.frame = CGRect(x: 0, y: 0, width: width, height: 197)
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            controller.view.layoutIfNeeded()

            let attribution = try XCTUnwrap(
                allLabels(in: controller.view).first { $0.accessibilityLabel == "Powered by KLIPY" }
            )
            XCTAssertTrue(attribution.adjustsFontSizeToFitWidth)
            let font = try XCTUnwrap(attribution.font)
            let needed = (attribution.text! as NSString).size(withAttributes: [.font: font]).width
            XCTAssertGreaterThanOrEqual(
                attribution.bounds.width, needed,
                "Attribution must fit without truncation at width \(width)"
            )
        }
    }

    func testMessagesRendererUsesA288PixelStickerCanvasForAConsistentSmallFootprint() throws {
        let sourceURL = try animatedGIF(frameCount: 30)
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let original = try XCTUnwrap(CGImageSourceCreateWithURL(sourceURL as CFURL, nil))
        let renderedURL = try TinyGIFAttachmentRenderer.render(
            sourceURL: sourceURL,
            identifier: "unit-test-\(UUID().uuidString)"
        )
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(renderedURL as CFURL, nil))
        let properties = try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        )
        XCTAssertEqual(TinyGIFAttachmentRenderer.canvasPixels, 288)
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 288)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 288)
        XCTAssertEqual(CGImageSourceGetCount(source), CGImageSourceGetCount(original))
        XCTAssertLessThanOrEqual(try dataSize(renderedURL), TinyGIFAttachmentRenderer.maximumFileBytes)
        XCTAssertNoThrow(try MSSticker(contentsOfFileURL: renderedURL, localizedDescription: "Tiny GIF"))
    }

    func testMessagesRendererUsesANewCacheVersionForThe288PixelStickerCanvas() throws {
        let sourceURL = try animatedGIF(frameCount: 1)
        defer { try? FileManager.default.removeItem(at: sourceURL) }

        let renderedURL = try TinyGIFAttachmentRenderer.render(
            sourceURL: sourceURL,
            identifier: "unit-test-cache-version-\(UUID().uuidString)"
        )
        defer { try? FileManager.default.removeItem(at: renderedURL) }

        XCTAssertTrue(renderedURL.lastPathComponent.contains("sticker-v16.gif"))
    }

    func testMessagesRendererLetterboxesSquareWideAndTallGIFsInsideCompactStickerContainers() throws {
        let cases: [(source: CGSize, expected: CGSize)] = [
            (CGSize(width: 200, height: 200), CGSize(width: 288, height: 288)),
            (CGSize(width: 400, height: 200), CGSize(width: 288, height: 144)),
            (CGSize(width: 200, height: 400), CGSize(width: 144, height: 288))
        ]

        for testCase in cases {
            let sourceURL = try animatedGIF(frameCount: 1, size: testCase.source)
            defer { try? FileManager.default.removeItem(at: sourceURL) }
            let renderedURL = try TinyGIFAttachmentRenderer.render(
                sourceURL: sourceURL,
                identifier: "unit-test-aspect-\(UUID().uuidString)"
            )
            defer { try? FileManager.default.removeItem(at: renderedURL) }

            let rendered = try XCTUnwrap(CGImageSourceCreateWithURL(renderedURL as CFURL, nil))
            let properties = try XCTUnwrap(
                CGImageSourceCopyPropertiesAtIndex(rendered, 0, nil) as? [CFString: Any]
            )
            let content = TinyGIFAttachmentRenderer.normalizedContentRect(for: testCase.source)

            XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 288)
            XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 288)
            XCTAssertEqual(content.size, testCase.expected)
            XCTAssertEqual(content.width / content.height, testCase.source.width / testCase.source.height, accuracy: 0.001)
            XCTAssertEqual(content.midX, 144, accuracy: 0.5)
            XCTAssertEqual(content.midY, 144, accuracy: 0.5)
        }
    }

    func testMessagesRendererRepeatedCallsReturnTheSameNormalizedAttachment() throws {
        let sourceURL = try animatedGIF(frameCount: 1, size: CGSize(width: 400, height: 200))
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let identifier = "unit-test-repeat-\(UUID().uuidString)"

        let first = try TinyGIFAttachmentRenderer.render(sourceURL: sourceURL, identifier: identifier)
        defer { try? FileManager.default.removeItem(at: first) }
        let firstData = try Data(contentsOf: first)
        let second = try TinyGIFAttachmentRenderer.render(sourceURL: sourceURL, identifier: identifier)

        XCTAssertEqual(second, first)
        XCTAssertEqual(try Data(contentsOf: second), firstData)
    }

    func testMessagesRendererPreservesVariedPerFrameDelays() throws {
        let sourceURL = try animatedGIF(frameDelays: [0.01, 0.03, 0.08, 0.12] + (0..<26).map { Double($0 % 5 + 1) * 0.03 })
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let renderedURL = try TinyGIFAttachmentRenderer.render(
            sourceURL: sourceURL,
            identifier: "unit-test-delays-\(UUID().uuidString)"
        )
        defer { try? FileManager.default.removeItem(at: renderedURL) }

        let sourceDelays = try frameDelays(at: sourceURL)
        let renderedDelays = try frameDelays(at: renderedURL)

        XCTAssertLessThan(try XCTUnwrap(sourceDelays.first), 0.02)
        XCTAssertEqual(renderedDelays.count, sourceDelays.count)
        for (rendered, source) in zip(renderedDelays, sourceDelays) {
            XCTAssertEqual(rendered, source, accuracy: 0.000_001)
        }
    }

    func testMessagesRendererKeepsAllFramesOfAComplexGIFWhenCompressionFits() throws {
        let sourceURL = try complexAnimatedGIF(frameCount: 40)
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let renderedURL = try TinyGIFAttachmentRenderer.render(
            sourceURL: sourceURL, identifier: "unit-test-palette-\(UUID().uuidString)"
        )
        defer { try? FileManager.default.removeItem(at: renderedURL) }
        let output = try XCTUnwrap(CGImageSourceCreateWithURL(renderedURL as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(output), 40)
        XCTAssertLessThanOrEqual(try dataSize(renderedURL), TinyGIFAttachmentRenderer.maximumFileBytes)
    }

    func testMessagesFrameReductionIncludesTheEnding() {
        for frameCount in [3, 18, 100, 301] {
            for maximumFrames in [2, 4, 10, 30] {
                let indices = TinyGIFAttachmentRenderer.sampledFrameIndices(
                    frameCount: frameCount, maximumFrames: maximumFrames
                )
                XCTAssertEqual(indices.first, 0)
                XCTAssertEqual(indices.last, frameCount - 1)
                XCTAssertEqual(Set(indices).count, indices.count)
                XCTAssertEqual(indices, indices.sorted())
            }
        }
    }

    func testMessagesRendererPreservesTheFullTimelineWhenReducingFrames() throws {
        let sourceURL = try complexAnimatedGIF(frameCount: 120)
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let renderedURL = try TinyGIFAttachmentRenderer.render(
            sourceURL: sourceURL,
            identifier: "unit-test-long-\(UUID().uuidString)"
        )
        defer { try? FileManager.default.removeItem(at: renderedURL) }
        let originalDelays = try frameDelays(at: sourceURL)
        let outputDelays = try frameDelays(at: renderedURL)
        XCTAssertGreaterThan(outputDelays.count, 1)
        XCTAssertLessThan(outputDelays.count, originalDelays.count)
        XCTAssertEqual(outputDelays.reduce(0, +), originalDelays.reduce(0, +), accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(outputDelays.last), try XCTUnwrap(originalDelays.last), accuracy: 0.001)
        let output = try XCTUnwrap(CGImageSourceCreateWithURL(renderedURL as CFURL, nil))
        let lastFrame = try XCTUnwrap(CGImageSourceCreateImageAtIndex(output, outputDelays.count - 1, nil))
        let center = try XCTUnwrap(lastFrame.cropping(to: CGRect(x: 144, y: 144, width: 1, height: 1)))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(center, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixel = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(Array(UnsafeBufferPointer(start: pixel, count: 4)), [255, 255, 255, 255], "The distinctive final frame must survive fallback encoding")
        XCTAssertLessThanOrEqual(try dataSize(renderedURL), TinyGIFAttachmentRenderer.maximumFileBytes)
        XCTAssertNoThrow(try MSSticker(contentsOfFileURL: renderedURL, localizedDescription: "Long GIF"))
    }

    func testMessagesRendererKeepsAComplexGIFAnimatedWithinStickerBudget() throws {
        let sourceURL = try complexAnimatedGIF(frameCount: 18)
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let renderedURL = try TinyGIFAttachmentRenderer.render(
            sourceURL: sourceURL,
            identifier: "unit-test-complex-\(UUID().uuidString)"
        )
        defer { try? FileManager.default.removeItem(at: renderedURL) }

        let rendered = try XCTUnwrap(CGImageSourceCreateWithURL(renderedURL as CFURL, nil))
        let properties = try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(rendered, 0, nil) as? [CFString: Any]
        )

        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 288)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 288)
        XCTAssertGreaterThan(CGImageSourceGetCount(rendered), 1)
        XCTAssertLessThanOrEqual(try dataSize(renderedURL), TinyGIFAttachmentRenderer.maximumFileBytes)
        XCTAssertNoThrow(try MSSticker(contentsOfFileURL: renderedURL, localizedDescription: "Complex GIF"))
    }

    func testMessagesRendererConcurrentCallsUseOneValidCachedWinner() async throws {
        let sourceURL = try animatedGIF(frameCount: 12)
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let identifier = "unit-test-race-\(UUID().uuidString)"

        let renderedURLs = try await withThrowingTaskGroup(
            of: URL.self,
            returning: [URL].self
        ) { group in
            for _ in 0..<12 {
                group.addTask {
                    try TinyGIFAttachmentRenderer.render(
                        sourceURL: sourceURL,
                        identifier: identifier
                    )
                }
            }

            var urls: [URL] = []
            for try await url in group {
                urls.append(url)
            }
            return urls
        }
        let renderedURL = try XCTUnwrap(renderedURLs.first)
        defer { try? FileManager.default.removeItem(at: renderedURL) }

        XCTAssertEqual(Set(renderedURLs).count, 1)
        let rendered = try XCTUnwrap(
            CGImageSourceCreateWithURL(renderedURL as CFURL, nil)
        )
        XCTAssertGreaterThan(CGImageSourceGetCount(rendered), 1)
        XCTAssertLessThanOrEqual(CGImageSourceGetCount(rendered), 12)
    }

    func testMessagesRendererAtomicClaimNeverDeletesAnExistingWinner() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tiny-gifs-claim-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let temporary = directory.appendingPathComponent("contender.gif")
        let destination = directory.appendingPathComponent("winner.gif")
        let winner = Data("valid winner".utf8)
        try Data("late contender".utf8).write(to: temporary)
        try winner.write(to: destination)

        let claimed = try TinyGIFAttachmentRenderer.claimDestination(
            with: temporary,
            at: destination
        )

        XCTAssertEqual(claimed, destination)
        XCTAssertEqual(try Data(contentsOf: destination), winner)
    }

    @MainActor
    func testSendEntryPointCallsThePlatformBeforeReturningToTheRunLoop() throws {
        let stickerURL = try animatedGIF(frameCount: 1)
        defer { try? FileManager.default.removeItem(at: stickerURL) }
        let conversation = RecordingTinyGIFConversation()
        TinyGIFMessageSender.startSend(
            stickerURL: stickerURL, localizedDescription: "Prepared GIF", conversation: conversation,
            completionHandler: nil
        )
        XCTAssertEqual(conversation.sendCount, 1, "The platform API must be called synchronously; this does not verify delivery")
        XCTAssertEqual(conversation.sentSticker?.imageFileURL, stickerURL)
    }

    @MainActor
    func testStickerSendHelperCallsThePlatformSendAPI() async throws {
        let conversation = RecordingTinyGIFConversation()
        let stickerURL = try animatedGIF(frameCount: 1, size: CGSize(width: 288, height: 288))
        defer { try? FileManager.default.removeItem(at: stickerURL) }

        try await TinyGIFMessageSender.send(
            stickerURL: stickerURL,
            localizedDescription: "Example GIF",
            conversation: conversation
        )

        XCTAssertEqual(conversation.sentSticker?.imageFileURL, stickerURL)
        XCTAssertEqual(conversation.sentSticker?.localizedDescription, "Example GIF")
        XCTAssertEqual(conversation.sendCount, 1)
    }

    @MainActor
    func testMessagesSendPathSendsTheNormalizedStickerInsteadOfTheDrawerSource() async throws {
        let sourceURL = try animatedGIF(frameCount: 1, size: CGSize(width: 400, height: 200))
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let attachmentURL = try TinyGIFAttachmentRenderer.render(
            sourceURL: sourceURL,
            identifier: "unit-test-send-\(UUID().uuidString)"
        )
        defer { try? FileManager.default.removeItem(at: attachmentURL) }
        let conversation = RecordingTinyGIFConversation()

        try await TinyGIFMessageSender.send(
            stickerURL: attachmentURL,
            localizedDescription: "Example GIF",
            conversation: conversation
        )

        XCTAssertEqual(conversation.sentSticker?.imageFileURL, attachmentURL)
        XCTAssertNotEqual(conversation.sentSticker?.imageFileURL, sourceURL)
        let rendered = try XCTUnwrap(CGImageSourceCreateWithURL(attachmentURL as CFURL, nil))
        let properties = try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(rendered, 0, nil) as? [CFString: Any]
        )
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 288)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 288)
        XCTAssertLessThanOrEqual(try dataSize(attachmentURL), TinyGIFAttachmentRenderer.maximumFileBytes)
    }

    private func animatedGIF(
        frameCount: Int,
        frameDelays: [TimeInterval]? = nil,
        size: CGSize = CGSize(width: 96, height: 64)
    ) throws -> URL {
        if let frameDelays {
            XCTAssertEqual(frameDelays.count, frameCount)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tiny-gifs-test-\(UUID().uuidString).gif")
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.gif.identifier as CFString,
                frameCount,
                nil
            )
        )
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        for index in 0..<frameCount {
            let image = UIGraphicsImageRenderer(size: size).image { context in
                UIColor(
                    hue: CGFloat(index) / CGFloat(frameCount),
                    saturation: 0.9,
                    brightness: 0.9,
                    alpha: 1
                ).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            let frame = try XCTUnwrap(image.cgImage)
            let delay = frameDelays?[index] ?? 0.04
            CGImageDestinationAddImage(destination, frame, [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay,
                    kCGImagePropertyGIFUnclampedDelayTime: delay
                ]
            ] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func animatedGIF(frameDelays: [TimeInterval]) throws -> URL {
        try animatedGIF(frameCount: frameDelays.count, frameDelays: frameDelays)
    }

    private func complexAnimatedGIF(frameCount: Int) throws -> URL {
        let size = CGSize(width: 320, height: 320)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tiny-gifs-complex-test-\(UUID().uuidString).gif")
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.gif.identifier as CFString,
                frameCount,
                nil
            )
        )
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)

        let gridCount = 20
        let cellSize = size.width / CGFloat(gridCount)
        for frameIndex in 0..<frameCount {
            let image = UIGraphicsImageRenderer(size: size).image { context in
                for row in 0..<gridCount {
                    for column in 0..<gridCount {
                        let seed = (row * 37 + column * 19 + frameIndex * 13) % 256
                        UIColor(
                            hue: CGFloat(seed) / 256,
                            saturation: 0.55 + CGFloat((row + frameIndex) % 4) * 0.1,
                            brightness: 0.55 + CGFloat((column + frameIndex) % 4) * 0.1,
                            alpha: 1
                        ).setFill()
                        context.fill(CGRect(
                            x: CGFloat(column) * cellSize,
                            y: CGFloat(row) * cellSize,
                            width: cellSize,
                            height: cellSize
                        ))
                    }
                }
                if frameIndex == frameCount - 1 {
                    UIColor.white.setFill()
                    context.fill(CGRect(origin: .zero, size: size))
                }
            }
            CGImageDestinationAddImage(destination, try XCTUnwrap(image.cgImage), [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: 0.04,
                    kCGImagePropertyGIFUnclampedDelayTime: 0.04
                ]
            ] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func frameDelays(at url: URL) throws -> [TimeInterval] {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try (0..<CGImageSourceGetCount(source)).map { index in
            let properties = try XCTUnwrap(
                CGImageSourceCopyPropertiesAtIndex(source, index, nil)
                    as? [CFString: Any]
            )
            let gif = try XCTUnwrap(
                properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            )
            let delay = (
                gif[kCGImagePropertyGIFUnclampedDelayTime]
                    ?? gif[kCGImagePropertyGIFDelayTime]
            ) as? NSNumber
            return try XCTUnwrap(delay).doubleValue
        }
    }

    private func klipyPage(ids: [String], hasNext: Bool) throws -> KlipyPage {
        let items = ids.map { id in
            "{\"id\":\"\(id)\",\"slug\":\"item-\(id)\",\"type\":\"gif\",\"title\":\"Title \(id)\",\"file\":{\"sm\":{\"gif\":{\"url\":\"https://invalid.invalid/\(id)-preview.gif\"}},\"hd\":{\"gif\":{\"url\":\"https://invalid.invalid/\(id)-full.gif\"}}}}"
        }.joined(separator: ",")
        let json = "{\"result\":true,\"data\":{\"has_next\":\(hasNext),\"data\":[\(items)]}}"
        return try JSONDecoder().decode(KlipyPage.self, from: Data(json.utf8))
    }

    @MainActor
    private func makeKeyboard(height: CGFloat, width: CGFloat) -> KeyboardViewController {
        let controller = KeyboardViewController()
        controller.loadViewIfNeeded()
        controller.resourceBundle = Bundle(for: type(of: self))
        controller.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        controller.view.layoutIfNeeded()
        return controller
    }

    private func viewWithIdentifier(_ identifier: String, in root: UIView) -> UIView? {
        if root.accessibilityIdentifier == identifier { return root }
        for subview in root.subviews {
            if let match = viewWithIdentifier(identifier, in: subview) { return match }
        }
        return nil
    }

    private func allButtons(in view: UIView) -> [UIButton] {
        var buttons: [UIButton] = []
        if let button = view as? UIButton { buttons.append(button) }
        for subview in view.subviews {
            buttons.append(contentsOf: allButtons(in: subview))
        }
        return buttons
    }

    @MainActor
    private func waitUntil(timeout: TimeInterval = 3, _ predicate: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private func allLabels(in view: UIView) -> [UILabel] {
        var labels: [UILabel] = []
        if let label = view as? UILabel { labels.append(label) }
        for subview in view.subviews {
            labels.append(contentsOf: allLabels(in: subview))
        }
        return labels
    }

    private func dataSize(_ url: URL) throws -> Int { try Data(contentsOf: url).count }
}

@MainActor
private final class StubTinyGIFConversation: TinyGIFConversationSending {
    let tinyGIFConversationKey: String
    private(set) var sentSticker: MSSticker?
    private(set) var sendCount = 0

    init(key: String) {
        tinyGIFConversationKey = key
    }

    func send(
        _ sticker: MSSticker,
        completionHandler: (@Sendable (Error?) -> Void)?
    ) {
        sentSticker = sticker
        sendCount += 1
        completionHandler?(nil)
    }
}

@MainActor
private final class RecordingTinyGIFConversation: TinyGIFConversationSending {
    let tinyGIFConversationKey = "recording"
    private(set) var sentSticker: MSSticker?
    private(set) var sendCount = 0

    func send(
        _ sticker: MSSticker,
        completionHandler: (@Sendable (Error?) -> Void)?
    ) {
        sentSticker = sticker
        sendCount += 1
        completionHandler?(nil)
    }
}