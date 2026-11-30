import XCTest

/// Headless end-to-end checks on the simulator with the real models and the bundled sample photos. Every step
/// asserts what is visible; `step` logs "E2E-STEP|<n>|<name>|pass" lines that the QA report tabulates.
final class EndToEndTests: XCTestCase {
    /// Model loading on a CPU-only simulator takes up to about 40 s on a cold start.
    static let modelTimeout: TimeInterval = 90
    static let screenTimeout: TimeInterval = 20

    private var stepNumber = 0

    override func setUp() async throws {
        continueAfterFailure = false
    }

    @MainActor
    private func step(_ name: String, _ body: () throws -> Void) rethrows {
        stepNumber += 1
        try XCTContext.runActivity(named: "E2E \(stepNumber): \(name)") { _ in try body() }
        print("E2E-STEP|\(stepNumber)|\(name)|pass")
    }

    /// QA evidence: writes the screen to the host's QA folder when the simulator can reach it.
    @MainActor
    private func saveScreenshot(_ name: String) {
        let folder = URL(filePath: "/tmp/livescope-qa/shots")
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        do {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: name))
        } catch {
            print("E2E-NOTE|screenshot \(name) not saved: \(error)")
        }
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    func testEndToEnd() throws {
        var app = launch(["-livescopeResetSettings"])

        try step("first launch opens S0 intro with Start and sample photos, and no camera prompt") {
            XCTAssertTrue(app.buttons["Start microscope"].waitForExistence(timeout: Self.screenTimeout))
            XCTAssertTrue(app.buttons["Try sample photos"].exists)
            XCTAssertFalse(springboard.alerts.firstMatch.exists)
        }

        try step("Try sample photos opens S1 sample mode with a filled rail at Fine") {
            app.buttons["Try sample photos"].tap()
            XCTAssertTrue(app.buttons["Use camera"].waitForExistence(timeout: Self.screenTimeout))
            XCTAssertTrue(railItems(app).firstMatch.waitForExistence(timeout: Self.modelTimeout))
            waitUntil(railItems(app).count == 5, timeout: Self.screenTimeout)
            XCTAssertEqual(railItems(app).count, 5)
            XCTAssertEqual(levelControl(app).value as? String, "Fine, 8,192 features")
        }

        try step("changing the level changes the rail and the Map") {
            let fineRail = railLabels(app)
            let fineImage = cameraImage(app).screenshot().pngRepresentation
            levelControl(app).coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.5)).tap()
            waitUntil((levelControl(app).value as? String) == "Coarse, 512 features", timeout: Self.screenTimeout)
            XCTAssertEqual(levelControl(app).value as? String, "Coarse, 512 features")
            waitUntil(railLabels(app) != fineRail, timeout: Self.screenTimeout)
            XCTAssertNotEqual(railLabels(app), fineRail, "rail at Coarse")
            sleep(1)
            XCTAssertNotEqual(cameraImage(app).screenshot().pngRepresentation, fineImage, "Map at Coarse")
            levelControl(app).coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.5)).tap()
            waitUntil(railLabels(app) == fineRail, timeout: Self.screenTimeout)
            XCTAssertEqual(railLabels(app), fineRail, "back at Fine the rail is the same")
        }

        try step("tapping the dog's nose freezes the frame and opens S2 with rows") {
            tapDogNose(app)
            XCTAssertTrue(app.otherElements["inspectorHeader"].waitForExistence(timeout: Self.screenTimeout)
                || app.staticTexts["inspectorHeader"].exists || app.descendants(matching: .any)["inspectorHeader"].exists)
            XCTAssertTrue(app.buttons["Resume"].exists)
            let ablates = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ablate '"))
            XCTAssertTrue(ablates.firstMatch.exists)
            let header = app.descendants(matching: .any)["inspectorHeader"].label
            let count = Int(header.components(separatedBy: ", ").last?.components(separatedBy: " ").first ?? "") ?? -1
            print("E2E-NOTE|inspector header '\(header)' with \(ablates.count) Ablate buttons")
            XCTAssertEqual(ablates.count, count, "one Ablate per active feature, no duplicated rows")
        }

        try step("Ablate on dog nose opens S5: three readout rows with a top-class change") {
            ablateButton(app, named: "dog nose").tap()
            XCTAssertTrue(app.buttons["Go live"].waitForExistence(timeout: Self.screenTimeout))
            let rows = app.descendants(matching: .any).matching(identifier: "readoutRow")
            waitUntil(rows.count == 3, timeout: Self.screenTimeout)
            XCTAssertEqual(rows.count, 3)
            let delta = NSPredicate(format: "label CONTAINS 'top class change'")
            waitUntil(rows.matching(delta).count == 2, timeout: Self.modelTimeout)
            XCTAssertEqual(rows.matching(delta).count, 2, "feature and control rows show their change")
            XCTAssertTrue(app.descendants(matching: .any)["causalHeader"].label.contains("dog nose"))
        }

        try step("Go live switches S5 to live and keeps the readout") {
            app.buttons["Go live"].tap()
            XCTAssertTrue(app.buttons["Freeze"].waitForExistence(timeout: Self.screenTimeout))
            let rows = app.descendants(matching: .any).matching(identifier: "readoutRow")
            waitUntil(rows.matching(NSPredicate(format: "label CONTAINS 'top class change'")).count == 2, timeout: Self.modelTimeout)
            XCTAssertEqual(rows.count, 3)
            app.buttons["Back"].tap()
            XCTAssertTrue(railItems(app).firstMatch.waitForExistence(timeout: Self.screenTimeout))
        }

        try step("S3 search finds dog nose and S4 opens its detail") {
            app.buttons["Browse features"].tap()
            let search = app.textFields["Search labels"]
            XCTAssertTrue(search.waitForExistence(timeout: Self.screenTimeout))
            search.tap()
            search.typeText("dog nose")
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'dog nose,'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: Self.screenTimeout))
            row.tap()
            XCTAssertTrue(app.buttons["Find in camera"].waitForExistence(timeout: Self.screenTimeout))
            XCTAssertTrue(app.staticTexts["dog nose"].exists)
        }

        try step("Find in camera closes the sheet and spotlights the feature with its callout") {
            app.buttons["Find in camera"].tap()
            let callout = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Strongest at patch' AND label CONTAINS 'dog nose'")).firstMatch
            XCTAssertTrue(callout.waitForExistence(timeout: Self.screenTimeout))
            XCTAssertFalse(app.textFields["Search labels"].exists)
        }

        try step("S6 toggles persist across a relaunch") {
            app.buttons["Settings"].tap()
            let unlabelled = app.buttons["Show unlabelled features"]
            XCTAssertTrue(unlabelled.waitForExistence(timeout: Self.screenTimeout))
            XCTAssertEqual(unlabelled.value as? String, "Off")
            unlabelled.tap()
            XCTAssertEqual(unlabelled.value as? String, "On")
            let hud = app.buttons["Show HUD"]
            let hudBefore = hud.value as? String
            hud.tap()
            XCTAssertNotEqual(hud.value as? String, hudBefore)
            let hudAfter = hud.value as? String
            app.terminate()
            app = launch(["-livescopeScenario", "sample=0"])
            XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: Self.screenTimeout))
            app.buttons["Settings"].tap()
            XCTAssertTrue(app.buttons["Show unlabelled features"].waitForExistence(timeout: Self.screenTimeout))
            XCTAssertEqual(app.buttons["Show unlabelled features"].value as? String, "On")
            XCTAssertEqual(app.buttons["Show HUD"].value as? String, hudAfter)
        }

        try step("About lists each bundled sample photo with author, links, CC BY 2.0 and the changes") {
            let header = app.staticTexts["Sample photos (Open Images V7)"]
            for _ in 0..<12 where !(header.exists && header.isHittable) { app.swipeUp() }
            XCTAssertTrue(header.exists)
            for author in ["Fermented Thoughts", "Autoviva", "brett jordan", "EO Waterbrunn"] {
                let credit = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'CC BY 2.0' AND label CONTAINS 'modified:'", author))
                XCTAssertEqual(credit.count, 1, author)
            }
            app.swipeUp()
            saveScreenshot("iphone16pro-S6-about-sampleCredits.png")
            app.terminate()
        }

        try step("missing model shows S1 modelError with Try again") {
            app = launch(["-livescopeFault", "modelMissing", "-livescopeScenario", "sample=0"])
            XCTAssertTrue(app.staticTexts["The model could not be loaded"].waitForExistence(timeout: Self.modelTimeout))
            XCTAssertTrue(app.buttons["Try again"].exists)
            app.terminate()
        }

        try step("missing catalog shows S3 catalogMissing") {
            app = launch(["-livescopeFault", "catalogMissing", "-livescopeScenario", "sample=0;state=S3-catalogMissing"])
            XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: Self.modelTimeout))
            XCTAssertTrue(app.staticTexts["The model could not be loaded"].exists)
            app.terminate()
        }

        try step("denying the camera on Start shows S1 cameraDenied with Open Settings") {
            app.resetAuthorizationStatus(for: .camera)
            app = launch(["-livescopeResetSettings"])
            XCTAssertTrue(app.buttons["Start microscope"].waitForExistence(timeout: Self.screenTimeout))
            app.buttons["Start microscope"].tap()
            let deny = springboard.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
            // Matches the English system prompt; the QA simulators run in English.
            XCTAssertTrue(deny.waitForExistence(timeout: Self.screenTimeout), "the camera prompt appears only now")
            deny.tap()
            XCTAssertTrue(app.staticTexts["Camera access is off"].waitForExistence(timeout: Self.screenTimeout))
            XCTAssertTrue(app.buttons["Open Settings"].exists)
            app.terminate()
        }
    }
}

/// One clip per demo scene, recorded from outside with `simctl io recordVideo`; each paces itself for footage.
final class DemoSceneTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchOnDog(_ extra: String = "") -> XCUIApplication {
        let app = XCUIApplication()
        // Demo footage: default settings, no debug HUD.
        app.launchArguments = ["-livescopeDemo", "-livescopeScenario", "sample=0;level=fine" + extra]
        app.launch()
        XCTAssertTrue(railItems(app).firstMatch.waitForExistence(timeout: EndToEndTests.modelTimeout))
        sleep(2)
        return app
    }

    @MainActor
    func testScene1SampleModeLevels() {
        let app = launchOnDog()
        for offset in [0.17, 0.5, 0.83, 0.5, 0.17, 0.83] {
            levelControl(app).coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.5)).tap()
            sleep(2)
        }
        for index in [1, 2, 0] {
            app.buttons["Sample photo \(index + 1)"].tap()
            sleep(3)
        }
    }

    @MainActor
    func testScene2Inspector() {
        let app = launchOnDog()
        tapDogNose(app)
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10))
        sleep(3)
        app.scrollViews.firstMatch.swipeUp()
        sleep(2)
        app.buttons["Resume"].tap()
        sleep(2)
    }

    /// The Fine rail's "dog nose" (the gallery's #4432), reached as a person would: spotlight it from the rail,
    /// tap its strongest patch, and Ablate it in the inspector's Fine group. Logs the readout for the clip's JSON.
    @MainActor
    func testScene3AblationFrozen() throws {
        let app = launchOnDog()
        try ablateFineDogNose(app)
        let rows = app.descendants(matching: .any).matching(identifier: "readoutRow")
        waitUntil(rows.matching(NSPredicate(format: "label CONTAINS 'top class change'")).count == 2, timeout: EndToEndTests.modelTimeout)
        print("SCENE3|header|\(app.descendants(matching: .any)["causalHeader"].label)")
        for (index, element) in rows.allElementsBoundByIndex.enumerated() { print("SCENE3|row\(index)|\(element.label)") }
        sleep(5)
    }

    @MainActor
    func testScene4GoLive() throws {
        let app = launchOnDog()
        try ablateFineDogNose(app)
        XCTAssertTrue(app.buttons["Go live"].waitForExistence(timeout: 20))
        let rows = app.descendants(matching: .any).matching(identifier: "readoutRow")
        waitUntil(rows.matching(NSPredicate(format: "label CONTAINS 'top class change'")).count == 2, timeout: EndToEndTests.modelTimeout)
        sleep(3)
        app.buttons["Go live"].tap()
        sleep(4)
        app.buttons["Freeze"].tap()
        sleep(3)
    }

    /// Rail "dog nose" -> its strongest patch -> Ablate in the inspector's FINE group (S5 frozen on #4432).
    @MainActor
    private func ablateFineDogNose(_ app: XCUIApplication) throws {
        let railDogNose = railItems(app).matching(NSPredicate(format: "label BEGINSWITH 'Feature, dog nose,'")).firstMatch
        XCTAssertTrue(railDogNose.waitForExistence(timeout: 10))
        railDogNose.tap()
        let callout = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Strongest at patch '")).firstMatch
        XCTAssertTrue(callout.waitForExistence(timeout: 10))
        sleep(2)
        let calloutLabel = callout.label
        let patch = Int(calloutLabel.dropFirst("Strongest at patch ".count).prefix { $0.isNumber }) ?? 0
        XCTAssertGreaterThan(patch, 0)
        let row = (patch - 1) / 16, column = (patch - 1) % 16
        cameraImage(app).coordinate(withNormalizedOffset: CGVector(dx: (Double(column) + 0.5) / 16, dy: (Double(row) + 0.5) / 16)).tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10))
        sleep(2)
        // The inspector's "FINE · 8K" group header (the level scale's own "FINE" is not a section).
        let fineHeader = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'FINE ·'")).firstMatch
        let dogNoseAblates = app.buttons.matching(NSPredicate(format: "label == 'Ablate dog nose'"))
        var fineAblate: XCUIElement?
        for _ in 0..<8 {
            if fineHeader.exists {
                fineAblate = dogNoseAblates.allElementsBoundByIndex
                    .filter { $0.isHittable && $0.frame.minY > fineHeader.frame.minY }
                    .min { $0.frame.minY < $1.frame.minY }
            }
            if fineAblate != nil { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        let ablate = try XCTUnwrap(fineAblate, "dog nose in the Fine group")
        sleep(1)
        ablate.tap()
    }

    @MainActor
    func testScene5BrowserDetailFind() {
        let app = launchOnDog()
        app.buttons["Browse features"].tap()
        let search = app.textFields["Search labels"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        sleep(1)
        search.tap()
        search.typeText("dog")
        sleep(2)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'dog nose,'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        sleep(3)
        app.buttons["Find in camera"].tap()
        sleep(4)
    }

    @MainActor
    func testScene6Settings() {
        let app = launchOnDog()
        app.buttons["Settings"].tap()
        let unlabelled = app.buttons["Show unlabelled features"]
        XCTAssertTrue(unlabelled.waitForExistence(timeout: 10))
        sleep(2)
        unlabelled.tap()
        sleep(1)
        unlabelled.tap()
        sleep(1)
        app.swipeUp()
        sleep(2)
        app.swipeDown()
        sleep(1)
        app.buttons["Close"].tap()
        sleep(2)
    }
}

// MARK: Shared helpers

@MainActor let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

@MainActor func railItems(_ app: XCUIApplication) -> XCUIElementQuery {
    app.descendants(matching: .any).matching(identifier: "railItem")
}

@MainActor func railLabels(_ app: XCUIApplication) -> [String] {
    railItems(app).allElementsBoundByIndex.map { $0.label.components(separatedBy: ", strength").first ?? $0.label }
}

@MainActor func levelControl(_ app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)["levelControl"]
}

@MainActor func cameraImage(_ app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)["cameraImage"]
}

/// The dog photo's nose and mouth sit around patch (9, 9) of the 16 x 16 grid; the camera area is the analysed square.
@MainActor func tapDogNose(_ app: XCUIApplication) {
    cameraImage(app).coordinate(withNormalizedOffset: CGVector(dx: 9.5 / 16, dy: 9.5 / 16)).tap()
}

/// The inspector's Ablate button for `name`, scrolling the rows if it is below the fold; the first one otherwise.
@MainActor func ablateButton(_ app: XCUIApplication, named name: String) -> XCUIElement {
    let named = app.buttons.matching(NSPredicate(format: "label == %@", "Ablate \(name)"))
    let visible = { named.allElementsBoundByIndex.first { $0.isHittable } }
    for _ in 0..<4 where visible() == nil {
        app.scrollViews.firstMatch.swipeUp()
    }
    return visible() ?? app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ablate '")).firstMatch
}

@MainActor func waitUntil(_ condition: @autoclosure () -> Bool, timeout: TimeInterval) {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition(), Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
}

/// Memory and performance soak (`docs/research/perf-proxy.md`): the live loop on the replayed sample photos at 30 fps,
/// cycling through every level, the inspector, S5 frozen and live, the browser and the detail, for
/// `LIVESCOPE_SOAK_SECONDS` (default 200; pass `TEST_RUNNER_LIVESCOPE_SOAK_SECONDS` to xcodebuild). The host script
/// samples the app's memory and CPU meanwhile; this test only drives the app and checks it keeps responding.
final class MemorySoakTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSoak() {
        let seconds = Double(ProcessInfo.processInfo.environment["LIVESCOPE_SOAK_SECONDS"] ?? "") ?? 200
        let app = XCUIApplication()
        app.launchArguments = ["-livescopeDemo", "-livescopeReplay", "30"]
        app.launch()
        XCTAssertTrue(railItems(app).firstMatch.waitForExistence(timeout: EndToEndTests.modelTimeout))
        let start = Date()
        var cycle = 0
        func mark(_ step: String) { print(String(format: "SOAK|%.0f|%d|%@", Date().timeIntervalSince(start), cycle, step)) }
        while Date().timeIntervalSince(start) < seconds {
            cycle += 1
            for offset in [0.17, 0.5, 0.83] {
                levelControl(app).coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.5)).tap()
                sleep(2)
            }
            mark("levels")
            tapDogNose(app)
            XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10))
            sleep(2)
            mark("inspector")
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ablate '")).firstMatch.tap()
            XCTAssertTrue(app.buttons["Go live"].waitForExistence(timeout: 20))
            sleep(3)
            mark("ablation frozen")
            app.buttons["Go live"].tap()
            XCTAssertTrue(app.buttons["Freeze"].waitForExistence(timeout: 10))
            sleep(6)
            mark("ablation live")
            app.buttons["Back"].tap()
            if app.buttons["Resume"].waitForExistence(timeout: 2) { app.buttons["Resume"].tap() }
            XCTAssertTrue(app.buttons["Browse features"].waitForExistence(timeout: 10))
            app.buttons["Browse features"].tap()
            XCTAssertTrue(app.textFields["Search labels"].waitForExistence(timeout: 10))
            for _ in 0..<4 { app.swipeUp() }
            mark("browser")
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS ' of patches'")).allElementsBoundByIndex.first { $0.isHittable }
            row?.tap()
            XCTAssertTrue(app.buttons["Find in camera"].waitForExistence(timeout: 10))
            sleep(2)
            mark("detail")
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(railItems(app).firstMatch.waitForExistence(timeout: 10))
            sleep(2)
        }
        mark("done")
    }
}
