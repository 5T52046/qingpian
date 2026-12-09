import XCTest
import UIKit

final class QingpianUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testFolderIconShowsGridWithAddAndRecordOnlyDeleteActions() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        let folderButton = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "更换文件夹")
        ).firstMatch
        XCTAssertTrue(folderButton.waitForExistence(timeout: 10))
        folderButton.tap()

        XCTAssertTrue(app.staticTexts["文件夹"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["1 个文件夹"]
                .waitForExistence(timeout: 5)
        )
        XCTAssertTrue(app.buttons["添加文件夹或文件"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH %@", "文件夹记录：")
            ).firstMatch.waitForExistence(timeout: 5)
        )

        let folderPageScreenshot = XCTAttachment(screenshot: app.screenshot())
        folderPageScreenshot.name = "文件夹记录页"
        folderPageScreenshot.lifetime = .keepAlways
        add(folderPageScreenshot)

        app.buttons["编辑文件夹"].tap()

        let folderRecord = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "文件夹记录：")
        ).firstMatch
        XCTAssertTrue(folderRecord.waitForExistence(timeout: 5))
        folderRecord.tap()

        let deleteButton = app.buttons["删除 1 项"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5))
        deleteButton.tap()
        XCTAssertTrue(
            app.staticTexts["本地文件夹和其中的文件不会被删除，之后仍可重新添加。"]
                .waitForExistence(timeout: 5)
        )
        let dialog = app.otherElements["app.dialog"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        XCTAssertEqual(dialog.frame.width, 300, accuracy: 0.5)
    }

    func testGallerySettingsCanReopen() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        let settingsButton = app.buttons["更多"]
        let settingsTitle = app.staticTexts["照片页设置"]

        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        openGallerySettings(in: app)
        XCTAssertTrue(settingsTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["app.buildInfo"]
                .waitForExistence(timeout: 5)
        )

        let dateToggle = app.switches["gallery.showDateGroups"]
        XCTAssertTrue(dateToggle.waitForExistence(timeout: 5))
        let initialDateToggleValue = dateToggle.value as? String
        dateToggle.coordinate(
            withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)
        ).tap()
        let toggledValue = initialDateToggleValue == "1" ? "0" : "1"
        let dateToggleChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", toggledValue),
            object: dateToggle
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [dateToggleChanged], timeout: 5),
            .completed
        )

        app.buttons["完成"].tap()
        XCTAssertTrue(settingsTitle.waitForNonExistence(timeout: 5))

        let reopenButton = app.buttons["更多"]
        XCTAssertTrue(reopenButton.waitForExistence(timeout: 5))
        let hittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"),
            object: reopenButton
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [hittable], timeout: 5),
            .completed
        )

        openGallerySettings(in: app)
        XCTAssertTrue(settingsTitle.waitForExistence(timeout: 5))
    }

    func testCleanupOpensAsIndependentPage() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]

        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["照片"].exists)
        XCTAssertFalse(app.buttons["清理"].exists)

        // The gallery no longer opens cleanup on a left swipe.
        galleryScroll.swipeLeft()
        XCTAssertFalse(
            cleanupDeck(in: app).waitForExistence(timeout: 1)
        )

        let cleanupButton = app.buttons["进入清理页"]
        XCTAssertTrue(cleanupButton.waitForExistence(timeout: 5))
        cleanupButton.tap()

        let cleanupDeck = cleanupDeck(in: app)
        XCTAssertTrue(cleanupDeck.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["preview.back"].exists)
        XCTAssertTrue(app.buttons["cleanup.back"].exists)
        XCTAssertFalse(
            app.descendants(matching: .any)["cleanup.pendingDeletion"].exists
        )
        XCTAssertTrue(app.buttons["cleanup.folder"].exists)
        XCTAssertFalse(galleryScroll.isHittable)
        XCTAssertFalse(app.buttons["更多"].isHittable)
        XCTAssertFalse(app.buttons["更多"].isHittable)
        XCTAssertFalse(
            app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH %@", "更换文件夹")
            ).firstMatch.isHittable
        )
        XCTAssertTrue(app.buttons["撤销"].exists)
        XCTAssertTrue(app.buttons["标记删除"].exists)
        XCTAssertTrue(app.buttons["下一张"].exists)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(
                forDuration: 0.05,
                thenDragTo: app.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)
                ),
                withVelocity: .slow,
                thenHoldForDuration: 0.05
        )
        XCTAssertTrue(cleanupDeck.exists)
        XCTAssertFalse(galleryScroll.isHittable)

        app.buttons["cleanup.back"].tap()
        XCTAssertFalse(cleanupDeck.waitForExistence(timeout: 1))
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 5))
    }

    func testPreviewThumbnailStripSelectionAndEnds() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        let photo = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "海滩.heic")
        ).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()

        let strip = thumbnailStrip(in: app)
        let counter = app.staticTexts["preview.pageCounter"]
        let title = app.staticTexts["preview.title"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertTrue(counter.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForLabel("海滩.heic", in: title, timeout: 5))
        let initialScreenshot = XCTAttachment(screenshot: app.screenshot())
        initialScreenshot.name = "缩略图初始位置"
        initialScreenshot.lifetime = .keepAlways
        add(initialScreenshot)

        let total = counter.label
            .split(separator: "/")
            .last?
            .trimmingCharacters(in: .whitespaces) ?? "0"

        let thumbnails = strip.buttons
        XCTAssertGreaterThan(thumbnails.count, 1)
        let target = thumbnails.element(boundBy: min(2, thumbnails.count - 1))
        let targetName = target.label
        revealPreviewChrome(app)
        target.tap()

        XCTAssertTrue(
            waitForLabel(targetName, in: title, timeout: 5)
        )

        for _ in 0..<9 {
            revealPreviewChrome(app)
            dragThumbnailStrip(strip, from: 0.72, to: 0.24)
        }
        let atEnd = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label == %@",
                "\(total) / \(total)"
            ),
            object: counter
        )
        XCTAssertEqual(XCTWaiter.wait(for: [atEnd], timeout: 5), .completed)
        let endScreenshot = XCTAttachment(screenshot: app.screenshot())
        endScreenshot.name = "缩略图末尾"
        endScreenshot.lifetime = .keepAlways
        add(endScreenshot)

        for _ in 0..<9 {
            revealPreviewChrome(app)
            dragThumbnailStrip(strip, from: 0.28, to: 0.76)
        }
        let atStart = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label == %@",
                "1 / \(total)"
            ),
            object: counter
        )
        XCTAssertEqual(XCTWaiter.wait(for: [atStart], timeout: 5), .completed)
        let startScreenshot = XCTAttachment(screenshot: app.screenshot())
        startScreenshot.name = "缩略图开头"
        startScreenshot.lifetime = .keepAlways
        add(startScreenshot)
    }

    func testPreviewChromeAutoHidesAndToggles() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "-appearance.mode",
            "light"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        let photo = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "海滩.heic")
        ).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()

        let back = app.buttons["preview.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)

        sleep(6)
        XCTAssertFalse(back.isHittable)
        let hiddenShot = XCTAttachment(screenshot: app.screenshot())
        hiddenShot.name = "chrome-hidden"
        hiddenShot.lifetime = .keepAlways
        add(hiddenShot)

        let center = app.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
        )
        center.tap()
        XCTAssertTrue(back.isHittable)
        let shownShot = XCTAttachment(screenshot: app.screenshot())
        shownShot.name = "chrome-shown"
        shownShot.lifetime = .keepAlways
        add(shownShot)

        center.tap()
        XCTAssertFalse(back.isHittable)
    }

    func testPreviewSwipeDownMatchesBackButton() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        let photo = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "海滩.heic")
        ).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()

        XCTAssertTrue(app.buttons["preview.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(thumbnailStrip(in: app).exists)
        app.swipeDown()
        XCTAssertTrue(
            app.buttons["preview.back"].waitForNonExistence(timeout: 5)
        )
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 5))

        openCleanup(from: app)
        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        deck.tap()

        XCTAssertTrue(app.buttons["preview.back"].waitForExistence(timeout: 5))
        XCTAssertFalse(thumbnailStrip(in: app).exists)
        app.swipeDown()
        XCTAssertTrue(
            app.buttons["preview.back"].waitForNonExistence(timeout: 5)
        )
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["cleanup.back"].exists)
    }

    func testCleanupCommandBarCanUndoMarkAndAdvance() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        openCleanup(from: app)

        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        let initialLabel = deck.label

        let next = app.buttons["下一张"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()

        let advanced = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", initialLabel),
            object: deck
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [advanced], timeout: 5),
            .completed
        )

        let undo = app.buttons["撤销"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        undo.tap()

        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", initialLabel),
            object: deck
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [restored], timeout: 5),
            .completed
        )

        let mark = app.buttons["标记删除"]
        XCTAssertTrue(mark.waitForExistence(timeout: 3))
        mark.tap()

        let pending = app.descendants(matching: .any)["cleanup.pendingDeletion"]
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertTrue(pending.label.hasPrefix("待删除 1 项"))

        undo.tap()
        XCTAssertTrue(pending.waitForNonExistence(timeout: 5))
    }

    func testCleanupCardTapOpensMediaPreview() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        openCleanup(from: app)

        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["浏览清理"].exists)
        XCTAssertFalse(app.staticTexts["图片"].exists)
        XCTAssertFalse(app.staticTexts["视频"].exists)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "清理页纯媒体预览"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        deck.tap()
        XCTAssertTrue(app.buttons["preview.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["preview.title"].waitForExistence(timeout: 5)
        )
        XCTAssertTrue(app.staticTexts["preview.pageCounter"].exists)
        XCTAssertFalse(thumbnailStrip(in: app).exists)
    }

    func testCleanupHorizontalSwipeAdvancesCardWithoutOpeningPreview() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        openCleanup(from: app)

        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        let initialLabel = deck.label

        deck.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5))
            .press(
                forDuration: 0.05,
                thenDragTo: deck.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5)
                ),
                withVelocity: .slow,
                thenHoldForDuration: 0.05
            )

        let cardAdvanced = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", initialLabel),
            object: deck
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [cardAdvanced], timeout: 5),
            .completed
        )
        XCTAssertTrue(app.buttons["cleanup.back"].exists)
        XCTAssertTrue(deck.exists)
    }

    func testGalleryReturnsToCleanupCurrentItem() throws {
        let stressFolder = try makeScrollStressFolder()
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            stressFolder.path
        ]
        app.launch()

        openCleanup(from: app)
        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))

        let next = app.buttons["下一张"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for _ in 0..<9 {
            next.tap()
        }

        let targetLabel = deck.label
        let targetName = targetLabel.split(
            whereSeparator: { $0 == "," || $0 == "\n" }
        ).first.map(String.init) ?? targetLabel
        XCTAssertFalse(targetName.isEmpty)

        app.buttons["cleanup.back"].tap()

        let tile = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", targetName)
        ).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5))

        let hittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"),
            object: tile
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [hittable], timeout: 5),
            .completed
        )
    }

    func testMarkedDeleteOffersLocalFileAndRecordOnlyChoices() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        openCleanup(from: app)
        let deck = cleanupDeck(in: app)
        deck.swipeUp()

        let markedItemsButton = app.buttons["cleanup.pendingDeletion"]
        XCTAssertTrue(markedItemsButton.waitForExistence(timeout: 5))
        // Deleting marked files is in the "已标记删除" sheet now.
        markedItemsButton.tap()
        let deleteButton = app.buttons["marked.delete"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5))
        deleteButton.tap()

        XCTAssertTrue(
            app.buttons["删除本地文件"].waitForExistence(timeout: 3)
        )
        let dialog = app.otherElements["app.dialog"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        XCTAssertEqual(dialog.frame.width, 300, accuracy: 0.5)
        let recordOnlyButton = app.buttons["仅移除记录"]
        XCTAssertTrue(recordOnlyButton.exists)
        recordOnlyButton.tap()
        XCTAssertTrue(
            app.staticTexts["没有已标记文件"].waitForExistence(timeout: 3)
        )
    }

    func testGalleryCommandBarUsesSingleHorizontalRow() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "-gallery.showsDateGroups",
            "NO",
            "-appearance.mode",
            "light"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        let folderButton = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "更换文件夹")
        ).firstMatch
        let cleanupButton = app.buttons["进入清理页"]
        let moreButton = app.buttons["更多"]
        let buttons = [cleanupButton, folderButton, moreButton]

        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        for (index, button) in buttons.enumerated() {
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertEqual(button.frame.midY, moreButton.frame.midY, accuracy: 1)
            XCTAssertEqual(button.frame.height, 60, accuracy: 1)

            if index > 0 {
                XCTAssertGreaterThan(
                    button.frame.minX,
                    buttons[index - 1].frame.maxX
                )
            }
        }
        XCTAssertEqual(cleanupButton.frame.width, 60, accuracy: 1)
        XCTAssertEqual(folderButton.frame.width, 164, accuracy: 1)
        XCTAssertEqual(moreButton.frame.width, 60, accuracy: 1)
        XCTAssertEqual(
            app.frame.maxY - cleanupButton.frame.maxY,
            34,
            accuracy: 1
        )
        XCTAssertTrue(galleryScroll.isHittable)
        XCTAssertFalse(app.buttons["照片"].exists)
        XCTAssertFalse(app.buttons["清理"].exists)

        let topScrimScreenshot = XCTAttachment(screenshot: app.screenshot())
        topScrimScreenshot.name = "照片页顶部渐变蒙层"
        topScrimScreenshot.lifetime = .keepAlways
        add(topScrimScreenshot)
    }

    func testGalleryCommandBarStaysVisibleAfterScrolling() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        let settingsButton = app.buttons["更多"]
        let filterButton = app.buttons["更多"]

        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        XCTAssertTrue(filterButton.exists)

        let start = app.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)
        )
        let destination = app.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)
        )
        start.press(
            forDuration: 0.1,
            thenDragTo: destination,
            withVelocity: .slow,
            thenHoldForDuration: 1
        )

        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        XCTAssertTrue(filterButton.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["照片"].exists)
        XCTAssertFalse(app.buttons["清理"].exists)
    }

    func testGalleryUltraWideImageStaysInsideItsColumn() throws {
        let folder = try makeAspectRatioLayoutFolder()
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            folder.path,
            "-gallery.density",
            "standard"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))

        let widePhoto = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "超宽照片")
        ).firstMatch
        XCTAssertTrue(widePhoto.waitForExistence(timeout: 5))
        XCTAssertEqual(
            widePhoto.frame.width,
            galleryScroll.frame.width / 2,
            accuracy: 2
        )

        let tiles = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", ".png")
        ).allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(tiles.count, 6)

        for firstIndex in tiles.indices {
            for secondIndex in tiles.indices where secondIndex > firstIndex {
                XCTAssertFalse(
                    tiles[firstIndex].frame.intersects(tiles[secondIndex].frame),
                    "\(tiles[firstIndex].label) overlaps \(tiles[secondIndex].label)"
                )
            }
        }

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "超宽图片列内布局"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testGalleryPinchChangesPhotoScaleAndDateStatus() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "--reset-gallery-density"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        XCTAssertTrue(
            waitForValue("两列标准网格", in: galleryScroll)
        )

        app.activate()
        XCTAssertTrue(galleryScroll.isHittable)
        galleryScroll.pinch(withScale: 2.2, velocity: 2.0)

        // The capsule only exists while the pinch is in flight; compact and
        // immersive layouts keep the photo surface clean.
        let zoomStatus = app.descendants(matching: .any)["gallery.zoomStatus"]
        XCTAssertTrue(
            waitForValue("单列大图", in: galleryScroll)
        )
        XCTAssertTrue(zoomStatus.waitForNonExistence(timeout: 3))

        let zoomedScreenshot = XCTAttachment(screenshot: app.screenshot())
        zoomedScreenshot.name = "照片页双指放大"
        zoomedScreenshot.lifetime = .keepAlways
        add(zoomedScreenshot)

        openGallerySettings(in: app)
        let standardDensity = app.buttons["标准排列"]
        XCTAssertTrue(standardDensity.waitForExistence(timeout: 5))
        standardDensity.tap()
        app.buttons["完成"].tap()

        XCTAssertTrue(
            waitForValue("两列标准网格", in: galleryScroll),
            "scroll=\(String(describing: galleryScroll.value))"
        )
    }

    func testGalleryPinchCanExpandOneColumnToTwoAndThree() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "--reset-gallery-density"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForValue("两列标准网格", in: galleryScroll))

        galleryScroll.pinch(withScale: 2.2, velocity: 2.0)
        XCTAssertTrue(waitForValue("单列大图", in: galleryScroll))
        Thread.sleep(forTimeInterval: 1.0)

        let twoColumnScroll = app.scrollViews["gallery.scroll"]
        twoColumnScroll.pinch(withScale: 0.6, velocity: -1.5)
        XCTAssertTrue(
            waitForValue("两列标准网格", in: twoColumnScroll),
            "value=\(String(describing: twoColumnScroll.value))"
        )
        Thread.sleep(forTimeInterval: 1.0)

        let threeColumnScroll = app.scrollViews["gallery.scroll"]
        threeColumnScroll.pinch(withScale: 0.6, velocity: -1.5)
        XCTAssertTrue(
            waitForValue("三列紧凑网格", in: threeColumnScroll),
            "value=\(String(describing: threeColumnScroll.value))"
        )
        Thread.sleep(forTimeInterval: 1.0)

        let cappedScroll = app.scrollViews["gallery.scroll"]
        cappedScroll.pinch(withScale: 0.6, velocity: -1.5)
        XCTAssertTrue(
            waitForValue("三列紧凑网格", in: cappedScroll),
            "A pinch-in must stop at the three-column maximum; value=\(String(describing: cappedScroll.value))"
        )
    }

    func testGalleryPinchCanShrinkTwoColumnsToThreeAndStopsThere() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "--reset-gallery-density"
        ]
        app.launch()

        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForValue("两列标准网格", in: galleryScroll))

        galleryScroll.pinch(withScale: 0.8, velocity: -1.0)
        XCTAssertTrue(waitForValue("三列紧凑网格", in: galleryScroll))

        galleryScroll.pinch(withScale: 0.8, velocity: -1.0)
        XCTAssertTrue(
            waitForValue("三列紧凑网格", in: galleryScroll),
            "A pinch-in must stop at the three-column maximum"
        )
    }

    func testAppearanceSupportsLightDarkAndSystem() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        let settingsButton = app.buttons["更多"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        openGallerySettings(in: app)

        let appearancePicker = app.descendants(matching: .any)["appearance.mode"]
        XCTAssertTrue(appearancePicker.waitForExistence(timeout: 5))

        selectAppearance("浅色", using: appearancePicker, in: app)
        let lightScreenshot = XCTAttachment(screenshot: app.screenshot())
        lightScreenshot.name = "浅色外观设置"
        lightScreenshot.lifetime = .keepAlways
        add(lightScreenshot)

        selectAppearance("跟随系统", using: appearancePicker, in: app)
        selectAppearance("深色", using: appearancePicker, in: app)

        let darkScreenshot = XCTAttachment(screenshot: app.screenshot())
        darkScreenshot.name = "深色外观设置"
        darkScreenshot.lifetime = .keepAlways
        add(darkScreenshot)

        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 5))

        let darkGalleryScreenshot = XCTAttachment(screenshot: app.screenshot())
        darkGalleryScreenshot.name = "深色照片页"
        darkGalleryScreenshot.lifetime = .keepAlways
        add(darkGalleryScreenshot)

        app.terminate()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "-appearance.mode",
            "light"
        ]
        app.launch()
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
    }

    func testGalleryRapidScrollingKeepsContentResponsive() throws {
        let stressFolder = try makeScrollStressFolder()
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            stressFolder.path
        ]
        app.launch()

        let settingsButton = app.buttons["更多"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))

        for _ in 0..<5 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
                .press(
                    forDuration: 0.01,
                    thenDragTo: app.coordinate(
                        withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)
                    ),
                    withVelocity: .fast,
                    thenHoldForDuration: 0.01
                )
        }

        for _ in 0..<4 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
                .press(
                    forDuration: 0.01,
                    thenDragTo: app.coordinate(
                        withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78)
                    ),
                    withVelocity: .fast,
                    thenHoldForDuration: 0.01
                )
        }

        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["清理"].exists)
        XCTAssertTrue(app.buttons["更多"].exists)
        XCTAssertFalse(app.buttons["照片"].exists)
        XCTAssertTrue(
            app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH %@", "scroll-")
            ).firstMatch.waitForExistence(timeout: 5)
        )

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "快速滚动后的照片页"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testPreviewContentIsCenteredOnScreen() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "--reset-gallery-density"
        ]
        app.launch()

        let beach = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "海滩.heic")
        ).firstMatch
        XCTAssertTrue(beach.waitForExistence(timeout: 10))
        beach.tap()

        XCTAssertTrue(
            app.buttons["返回"].waitForExistence(timeout: 5)
        )
        let backButton = app.buttons["返回"]
        XCTAssertLessThan(backButton.frame.maxX, app.frame.midX)
        XCTAssertLessThan(backButton.frame.maxY, app.frame.height * 0.2)
        XCTAssertEqual(
            backButton.frame.minX,
            16,
            accuracy: 2
        )
        XCTAssertEqual(
            app.staticTexts["preview.title"].frame.midX,
            app.frame.midX,
            accuracy: 2
        )
        let previewScreenshot = XCTAttachment(screenshot: app.screenshot())
        previewScreenshot.name = "预览页内容居中"
        previewScreenshot.lifetime = .keepAlways
        add(previewScreenshot)

        let previewImage = app.descendants(matching: .any)["preview.image"]
        XCTAssertTrue(previewImage.waitForExistence(timeout: 2))
        XCTAssertEqual(
            previewImage.frame.midY,
            app.frame.midY,
            accuracy: 2
        )

        app.buttons["返回"].tap()
        let video = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "功能演示.mov，视频")
        ).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        video.tap()

        XCTAssertTrue(
            app.buttons["返回"].waitForExistence(timeout: 5)
        )
        let previewVideo = app.descendants(matching: .any)["preview.video"]
        XCTAssertTrue(previewVideo.waitForExistence(timeout: 5))
        XCTAssertEqual(
            previewVideo.frame.midY,
            app.frame.midY,
            accuracy: 2
        )
        let videoScreenshot = XCTAttachment(screenshot: app.screenshot())
        videoScreenshot.name = "视频预览进度条上移"
        videoScreenshot.lifetime = .keepAlways
        add(videoScreenshot)
    }

    func testGalleryCanFilterImages() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 10))

        openCleanup(from: app)
        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        deck.swipeUp()
        XCTAssertTrue(
            app.buttons["cleanup.pendingDeletion"].waitForExistence(timeout: 5)
        )

        app.buttons["cleanup.back"].tap()
        let moreButton = app.buttons["更多"]
        XCTAssertTrue(moreButton.waitForExistence(timeout: 5))
        moreButton.tap()

        XCTAssertTrue(app.buttons["全部"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["图片"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["视频"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 3))

        app.buttons["图片"].tap()

        // The panel closes after choosing and the grid stays interactive.
        XCTAssertTrue(moreButton.waitForExistence(timeout: 5))
    }


    /// The photo page's settings live behind the "更多" panel now.
    private func openGallerySettings(in app: XCUIApplication) {
        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        let settings = app.buttons["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
    }

    private func openCleanup(from app: XCUIApplication) {
        let galleryScroll = app.scrollViews["gallery.scroll"]
        XCTAssertTrue(galleryScroll.waitForExistence(timeout: 10))
        let cleanupButton = app.buttons["进入清理页"]
        XCTAssertTrue(cleanupButton.waitForExistence(timeout: 5))
        cleanupButton.tap()
        XCTAssertTrue(
            cleanupDeck(in: app).waitForExistence(timeout: 5)
        )
    }

    private func makeScrollStressFolder() throws -> URL {
        let fileManager = FileManager.default
        let folder = URL(
            fileURLWithPath: "/tmp/QingpianScrollStress",
            isDirectory: true
        )
        let existingFiles = (try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil
        )) ?? []
        if existingFiles.count >= 36 {
            return folder
        }

        try? fileManager.removeItem(at: folder)
        try fileManager.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )

        let sizes = [
            CGSize(width: 320, height: 568),
            CGSize(width: 480, height: 360),
            CGSize(width: 400, height: 560),
            CGSize(width: 360, height: 360),
            CGSize(width: 360, height: 680),
            CGSize(width: 560, height: 400)
        ]
        let colors = [
            UIColor.systemGreen,
            .systemOrange,
            .systemBlue,
            .systemPink,
            .systemTeal,
            .systemYellow
        ]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        for index in 0..<36 {
            let size = sizes[index % sizes.count]
            let color = colors[index % colors.count]
            let image = UIGraphicsImageRenderer(
                size: size,
                format: format
            ).image { context in
                color.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            let data = try XCTUnwrap(image.pngData())
            let name = String(format: "scroll-%02d.png", index + 1)
            try data.write(to: folder.appendingPathComponent(name))
        }

        return folder
    }

    private func makeAspectRatioLayoutFolder() throws -> URL {
        let fileManager = FileManager.default
        let folder = URL(
            fileURLWithPath: "/tmp/QingpianAspectLayout",
            isDirectory: true
        )
        try? fileManager.removeItem(at: folder)
        try fileManager.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )

        let sizes = [
            CGSize(width: 1_600, height: 320),
            CGSize(width: 360, height: 680),
            CGSize(width: 480, height: 360),
            CGSize(width: 400, height: 560),
            CGSize(width: 360, height: 360),
            CGSize(width: 560, height: 400)
        ]
        let colors = [
            UIColor.systemBlue,
            .systemGreen,
            .systemOrange,
            .systemPink,
            .systemTeal,
            .systemYellow
        ]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        for (index, size) in sizes.enumerated() {
            let color = colors[index]
            let image = UIGraphicsImageRenderer(
                size: size,
                format: format
            ).image { context in
                color.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            let data = try XCTUnwrap(image.pngData())
            let name = index == 0
                ? "超宽照片.png"
                : String(format: "布局照片-%02d.png", index + 1)
            try data.write(to: folder.appendingPathComponent(name))
        }

        return folder
    }

    private func selectAppearance(
        _ title: String,
        using picker: XCUIElement,
        in app: XCUIApplication
    ) {
        picker.tap()

        let option = app.descendants(matching: .any)[title].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 2))
        option.tap()

        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label CONTAINS %@ OR value == %@",
                title,
                title
            ),
            object: picker
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [selected], timeout: 3),
            .completed
        )
    }

    private func waitForValue(
        _ expectedValue: String,
        in element: XCUIElement,
        timeout: TimeInterval = 5
    ) -> Bool {
        let valueChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "value CONTAINS %@",
                expectedValue
            ),
            object: element
        )
        return XCTWaiter.wait(for: [valueChanged], timeout: timeout) == .completed
    }

    private func waitForLabel(
        _ expectedLabel: String,
        in element: XCUIElement,
        timeout: TimeInterval = 5
    ) -> Bool {
        let labelChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label CONTAINS %@",
                expectedLabel
            ),
            object: element
        )
        return XCTWaiter.wait(for: [labelChanged], timeout: timeout) == .completed
    }

    func testSwipeUpShowsPendingDeletionAndSwipeDownUndoes() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "--reset-gallery-density"
        ]
        app.launch()

        openCleanup(from: app)
        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))

        let pending = app.descendants(matching: .any)["cleanup.pendingDeletion"]
        XCTAssertFalse(pending.exists)

        deck.swipeUp()
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertTrue(pending.label.hasPrefix("待删除 1 项"))

        // Tapping the pill opens the marked list.
        pending.tap()
        XCTAssertTrue(
            app.staticTexts["已标记删除"].waitForExistence(timeout: 5)
        )
        app.buttons["关闭"].tap()
        XCTAssertTrue(
            app.buttons["cleanup.back"].waitForExistence(timeout: 5)
        )

        deck.swipeUp()
        let counted = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label BEGINSWITH %@",
                "待删除 2 项"
            ),
            object: pending
        )
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 5), .completed)

        deck.swipeDown()
        let decremented = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label BEGINSWITH %@",
                "待删除 1 项"
            ),
            object: pending
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [decremented], timeout: 5),
            .completed
        )

        deck.swipeDown()
        XCTAssertTrue(pending.waitForNonExistence(timeout: 5))
    }

    func testSwipeMarkAndBatchUnmarkFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo-folder",
            "/tmp/QingpianDemo",
            "--reset-gallery-density"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["全部媒体"].exists)
        XCTAssertTrue(
            app.buttons.matching(
                NSPredicate(format: "label CONTAINS %@", "海滩.heic")
            ).firstMatch.waitForExistence(timeout: 5)
        )

        let galleryScreenshot = XCTAttachment(screenshot: app.screenshot())
        galleryScreenshot.name = "照片页布局"
        galleryScreenshot.lifetime = .keepAlways
        add(galleryScreenshot)

        let beach = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "海滩.heic")
        ).firstMatch
        beach.tap()

        let previewTitle = app.staticTexts["preview.title"]
        let pageCounter = app.staticTexts["preview.pageCounter"]
        let closePreviewButton = app.buttons["返回"]
        XCTAssertTrue(closePreviewButton.waitForExistence(timeout: 5))
        XCTAssertTrue(previewTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(pageCounter.waitForExistence(timeout: 5))

        let initialTitle = previewTitle.label
        let initialCounter = pageCounter.label
        app.swipeLeft()

        let movedForward = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", initialCounter),
            object: pageCounter
        )
        let movedWithLeftSwipe = XCTWaiter.wait(
            for: [movedForward],
            timeout: 3
        ) == .completed

        if movedWithLeftSwipe {
            XCTAssertNotEqual(previewTitle.label, initialTitle)
            app.swipeRight()
            let returned = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label == %@", initialCounter),
                object: pageCounter
            )
            XCTAssertEqual(
                XCTWaiter.wait(for: [returned], timeout: 3),
                .completed
            )
        } else {
            app.swipeRight()
            let movedBackward = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label != %@", initialCounter),
                object: pageCounter
            )
            XCTAssertEqual(
                XCTWaiter.wait(for: [movedBackward], timeout: 3),
                .completed
            )
            XCTAssertTrue(previewTitle.waitForExistence(timeout: 3))
            XCTAssertNotEqual(previewTitle.label, initialTitle)
        }

        closePreviewButton.tap()
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 5))

        openCleanup(from: app)
        let deck = cleanupDeck(in: app)
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["撤销"].exists)
        XCTAssertTrue(app.buttons["标记删除"].exists)
        XCTAssertTrue(app.buttons["下一张"].exists)

        let cleanupScreenshot = XCTAttachment(screenshot: app.screenshot())
        cleanupScreenshot.name = "清理页卡片与导航间距"
        cleanupScreenshot.lifetime = .keepAlways
        add(cleanupScreenshot)

        deck.swipeLeft()
        XCTAssertTrue(
            app.buttons["cleanup.pendingDeletion"].waitForNonExistence(timeout: 3)
        )

        deck.swipeUp()

        let markedItemsButton = app.buttons["cleanup.pendingDeletion"]
        XCTAssertTrue(markedItemsButton.waitForExistence(timeout: 5))
        markedItemsButton.tap()

        XCTAssertTrue(app.staticTexts["已标记删除"].waitForExistence(timeout: 5))
        let markedItemsScreenshot = XCTAttachment(screenshot: app.screenshot())
        markedItemsScreenshot.name = "已标记列表"
        markedItemsScreenshot.lifetime = .keepAlways
        add(markedItemsScreenshot)

        XCTAssertTrue(app.buttons["撤销 1 项"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["取消全选"].exists)
        XCTAssertTrue(
            app.buttons.matching(
                NSPredicate(format: "label CONTAINS %@", "已选择")
            ).firstMatch.exists
        )

        app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "撤销 ")
        ).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["没有已标记文件"].waitForExistence(timeout: 3))

        app.buttons["关闭"].tap()
        XCTAssertTrue(
            app.buttons["cleanup.pendingDeletion"].waitForNonExistence(timeout: 5)
        )

        let cleanupBackButton = app.buttons["cleanup.back"]
        XCTAssertTrue(cleanupBackButton.waitForExistence(timeout: 5))
        let cleanupBackButtonReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"),
            object: cleanupBackButton
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [cleanupBackButtonReady], timeout: 5),
            .completed
        )
        cleanupBackButton.tap()
        XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["照片"].exists)

        let dateHeaderText = app.staticTexts["gallery.dateHeader"]

        openGallerySettings(in: app)
        let settingsTitle = app.staticTexts["照片页设置"]
        XCTAssertTrue(settingsTitle.waitForExistence(timeout: 5))

        let dateToggle = app.switches["gallery.showDateGroups"]
        XCTAssertTrue(dateToggle.waitForExistence(timeout: 5))
        let datesWereShown = dateToggle.value as? String == "1"
        dateToggle.tap()
        let expectedToggleValue = datesWereShown ? "0" : "1"
        let toggleValueChanged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", expectedToggleValue),
            object: dateToggle
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [toggleValueChanged], timeout: 5),
            .completed
        )
        app.buttons["完成"].tap()
        XCTAssertTrue(settingsTitle.waitForNonExistence(timeout: 5))

        let dateGroupingScreenshot = XCTAttachment(screenshot: app.screenshot())
        dateGroupingScreenshot.name = "日期分组状态"
        dateGroupingScreenshot.lifetime = .keepAlways
        add(dateGroupingScreenshot)

        if datesWereShown {
            XCTAssertTrue(dateHeaderText.waitForNonExistence(timeout: 5))
        } else {
            XCTAssertTrue(dateHeaderText.waitForExistence(timeout: 5))
        }

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = datesWereShown ? "日期分组已关闭" : "日期分组已开启"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let reopenedSettingsButton = app.buttons["更多"]
        XCTAssertTrue(reopenedSettingsButton.waitForExistence(timeout: 5))
        let reopenedSettingsReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"),
            object: reopenedSettingsButton
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [reopenedSettingsReady], timeout: 5),
            .completed
        )
        openGallerySettings(in: app)
        XCTAssertTrue(settingsTitle.waitForExistence(timeout: 5))

        let reopenedDateToggle = app.switches["gallery.showDateGroups"]
        XCTAssertTrue(reopenedDateToggle.waitForExistence(timeout: 5))
        reopenedDateToggle.tap()
        let restoredToggleValue = datesWereShown ? "1" : "0"
        let toggleValueRestored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", restoredToggleValue),
            object: reopenedDateToggle
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [toggleValueRestored], timeout: 5),
            .completed
        )
        app.buttons["完成"].tap()
        let restoredDateGroupingScreenshot = XCTAttachment(screenshot: app.screenshot())
        restoredDateGroupingScreenshot.name = "日期分组已还原"
        restoredDateGroupingScreenshot.lifetime = .keepAlways
        add(restoredDateGroupingScreenshot)
        XCTAssertEqual(
            app.staticTexts["gallery.dateHeader"]
                .waitForExistence(timeout: 5),
            datesWereShown
        )
    }

    private func revealPreviewChrome(_ app: XCUIApplication) {
        let back = app.buttons["preview.back"]
        guard !back.isHittable else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        _ = back.waitForExistence(timeout: 1)
    }

    private func thumbnailStrip(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["preview.thumbnailStrip"]
    }

    private func dragThumbnailStrip(
        _ strip: XCUIElement,
        from startX: CGFloat,
        to endX: CGFloat
    ) {
        strip.coordinate(
            withNormalizedOffset: CGVector(dx: startX, dy: 0.5)
        )
        .press(
            forDuration: 0.05,
            thenDragTo: strip.coordinate(
                withNormalizedOffset: CGVector(dx: endX, dy: 0.5)
            ),
            withVelocity: .slow,
            thenHoldForDuration: 0.05
        )
    }

    private func cleanupDeck(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["cleanup.deck"]
    }

    /// Smoke test: after dragging the thumbnail rail, pull-to-dismiss must
    /// still work. Note the simulator does not reproduce the 2026-11-12
    /// regression itself (SwiftUI gestures ignore the inner collection view's
    /// interaction flag there), so this guards the happy path only.
    func testPreviewRailDragThenPullDownDismisses() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--demo-folder", "/tmp/QingpianDemo14"]
        app.launch()

        let photo = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "img_001")
        ).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20))
        photo.tap()

        let strip = app.descendants(matching: .any)["preview.thumbnailStrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        // A real finger drag on the rail (swipeRight alone does not trigger
        // the rail's own drag lifecycle).
        let from = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        from.press(forDuration: 0.2, thenDragTo: to)
        sleep(1)

        app.swipeDown()
        XCTAssertTrue(
            app.scrollViews["gallery.scroll"].waitForExistence(timeout: 5)
        )
    }
}
