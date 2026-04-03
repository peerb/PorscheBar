import AppKit
import Foundation

// Lightweight test runner for PorscheBar app-level code.
// Build: swiftc -swift-version 5 -target arm64-apple-macosx13.0 Sources/Models.swift Sources/KeychainHelper.swift Sources/BatteryIcon.swift Tests/Tests.swift -framework Security -framework AppKit -framework CoreGraphics

private var passed = 0
private var failed = 0

private func check(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("  FAIL [\(file):\(line)] \(message)")
    }
}

private func test(_ name: String, _ body: () -> Void) {
    print("  \(name)")
    body()
}

@main
struct TestRunner {
    static func main() {

        // ─── PorscheBarError ────────────────────────────────────────────────

        print("PorscheBarError")

        test("error descriptions") {
            check(PorscheBarError.notAuthenticated.localizedDescription == "Not authenticated", "notAuthenticated")
            check(PorscheBarError.captchaCancelled.localizedDescription == "Captcha cancelled", "captchaCancelled")
        }

        // ─── Keys Constants ─────────────────────────────────────────────────

        print("\nKeys Constants")

        test("key values are stable") {
            check(Keys.email == "email", "email key")
            check(Keys.password == "password", "password key")
            check(Keys.vin == "vin", "vin key")
            check(Keys.selectedVin == "selectedVin", "selectedVin key")
            check(Keys.credentialsConfigured == "credentialsConfigured", "credentialsConfigured key")
            check(Keys.refreshInterval == "refreshInterval", "refreshInterval key")
            check(Keys.defaultRefreshInterval == 300, "default refresh interval")
        }

        // ─── KeychainHelper ─────────────────────────────────────────────────

        print("\nKeychainHelper")

        test("save and load") {
            let key = "test_porschebar_\(UUID().uuidString)"
            KeychainHelper.save("hello", forKey: key)
            let loaded = KeychainHelper.load(forKey: key)
            check(loaded == "hello", "should load saved value")
            KeychainHelper.delete(forKey: key)
        }

        test("load returns nil for missing key") {
            let loaded = KeychainHelper.load(forKey: "nonexistent_porschebar_key_\(UUID().uuidString)")
            check(loaded == nil, "should return nil")
        }

        test("delete removes value") {
            let key = "test_porschebar_\(UUID().uuidString)"
            KeychainHelper.save("temporary", forKey: key)
            KeychainHelper.delete(forKey: key)
            let loaded = KeychainHelper.load(forKey: key)
            check(loaded == nil, "should be nil after delete")
        }

        test("overwrite existing value") {
            let key = "test_porschebar_\(UUID().uuidString)"
            KeychainHelper.save("first", forKey: key)
            KeychainHelper.save("second", forKey: key)
            let loaded = KeychainHelper.load(forKey: key)
            check(loaded == "second", "should be overwritten value")
            KeychainHelper.delete(forKey: key)
        }

        test("save empty string") {
            let key = "test_porschebar_\(UUID().uuidString)"
            KeychainHelper.save("", forKey: key)
            let loaded = KeychainHelper.load(forKey: key)
            check(loaded == "", "should load empty string")
            KeychainHelper.delete(forKey: key)
        }

        test("save unicode value") {
            let key = "test_porschebar_\(UUID().uuidString)"
            KeychainHelper.save("Tëst Pässwörd! 🔑", forKey: key)
            let loaded = KeychainHelper.load(forKey: key)
            check(loaded == "Tëst Pässwörd! 🔑", "should preserve unicode")
            KeychainHelper.delete(forKey: key)
        }

        test("delete nonexistent key returns false") {
            let result = KeychainHelper.delete(forKey: "nonexistent_\(UUID().uuidString)")
            check(result == false, "should return false")
        }

        // ─── imageFromDataURI ───────────────────────────────────────────────

        print("\nimageFromDataURI")

        test("valid PNG data URI") {
            // 1x1 red PNG as base64
            let png1x1 = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg=="
            let img = imageFromDataURI(png1x1)
            check(img != nil, "should decode valid PNG")
            check(img?.size.width == 1, "width should be 1")
            check(img?.size.height == 1, "height should be 1")
        }

        test("invalid base64 returns nil") {
            let bad = "data:image/png;base64,not-valid-base64!!!"
            check(imageFromDataURI(bad) == nil, "should return nil for invalid base64")
        }

        test("empty string returns nil") {
            check(imageFromDataURI("") == nil, "should return nil for empty string")
        }

        test("no comma returns nil") {
            check(imageFromDataURI("data:image/png;base64") == nil, "should return nil without comma")
        }

        test("valid base64 but not an image returns nil") {
            let notImage = "data:text/plain;base64,SGVsbG8gV29ybGQ="
            check(imageFromDataURI(notImage) == nil, "should return nil for non-image data")
        }

        // ─── makeBatteryIcon ────────────────────────────────────────────────

        print("\nmakeBatteryIcon")

        test("returns non-nil image") {
            let icon = makeBatteryIcon(percent: 50)
            check(icon.size.width > 0, "width should be positive")
            check(icon.size.height > 0, "height should be positive")
            check(icon.isTemplate, "should be template image")
        }

        test("0% and 100% don't crash") {
            let zero = makeBatteryIcon(percent: 0)
            let full = makeBatteryIcon(percent: 100)
            check(zero.size.width > 0, "0% should produce valid image")
            check(full.size.width > 0, "100% should produce valid image")
        }

        test("clamps out-of-range values") {
            let negative = makeBatteryIcon(percent: -10)
            let over = makeBatteryIcon(percent: 200)
            check(negative.size.width > 0, "negative percent should not crash")
            check(over.size.width > 0, "over 100% should not crash")
        }

        test("with range label expands width") {
            let noLabel = makeBatteryIcon(percent: 50)
            let withLabel = makeBatteryIcon(percent: 50, range: "183 km")
            check(withLabel.size.width >= noLabel.size.width, "label should expand or maintain width")
        }

        test("height is constant") {
            let a = makeBatteryIcon(percent: 0)
            let b = makeBatteryIcon(percent: 100, range: "999 km")
            check(a.size.height == b.size.height, "height should be constant regardless of content")
        }

        test("range extracts number before space") {
            // "183 km" → label should be "183", not the full string
            let icon = makeBatteryIcon(percent: 50, range: "183 km")
            let longIcon = makeBatteryIcon(percent: 50, range: "183 kilometers")
            // Both should use "183" as label, so same width
            check(icon.size.width == longIcon.size.width, "should extract first component before space")
        }

        test("nil range produces compact icon") {
            let icon = makeBatteryIcon(percent: 50, range: nil)
            check(icon.size.width > 0, "nil range should still produce valid icon")
        }

        // ─── Summary ────────────────────────────────────────────────────────

        print("\n\(passed + failed) tests: \(passed) passed, \(failed) failed")
        if failed > 0 { exit(1) }
    }
}
