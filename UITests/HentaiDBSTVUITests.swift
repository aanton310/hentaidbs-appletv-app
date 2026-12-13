import XCTest

final class HentaiDBSTVUITests: XCTestCase {
    private var app: XCUIApplication!
    private var remote: XCUIRemote!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        remote = XCUIRemote.shared
    }

    func testHomeSearchCatalogDetailAndLoginFlow() throws {
        app.launch()

        // 0. Lock screen: verify HS initials & native keyboard, unlock with "HSTV"
        let shiftBtn = app.buttons["lock_shift_button"].firstMatch
        XCTAssertTrue(shiftBtn.waitForExistence(timeout: 15), "Lock screen did not appear on launch")
        XCTAssertTrue(app.staticTexts["HS"].exists, "Expected masked initials 'HS' on lock screen")
        attachScreenshot(named: "00_Bloqueo_Inicial")

        focusAndSelectButton(shiftBtn)
        usleep(350_000)

        for keyLabel in ["H", "S", "T", "V"] {
            let keyBtn = app.buttons.matching(NSPredicate(format: "label == %@", keyLabel)).firstMatch
            XCTAssertTrue(keyBtn.waitForExistence(timeout: 5), "Keyboard key '\(keyLabel)' not found")
            focusAndSelectButton(keyBtn)
            usleep(250_000)
        }

        let enterBtn = app.buttons["lock_enter_button"].firstMatch
        XCTAssertTrue(enterBtn.exists, "Enter button not found on lock screen")
        focusAndSelectButton(enterBtn)

        XCTAssertTrue(app.tabBars.buttons["Inicio"].waitForExistence(timeout: 12), "App did not unlock with HSTV")

        let homeCard = app.buttons["home_media_card"].firstMatch
        let heroCard = app.buttons["hero_slide_card"].firstMatch
        XCTAssertTrue(heroCard.waitForExistence(timeout: 35) || homeCard.waitForExistence(timeout: 10), "Home feed did not load")
        sleep(3)
        attachScreenshot(named: "01_Inicio")

        // Native .searchable Buscar tab
        moveToTabBarAndSelect(tabTitle: "Buscar")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10), "Native tvOS .searchable missing")
        sleep(2)
        attachScreenshot(named: "02_Buscar_Inicial")

        let focusedQuickTerm = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick_term_' AND hasFocus == 1")).firstMatch
        var landed = false
        for _ in 0..<8 {
            if focusedQuickTerm.exists {
                landed = true
                break
            }
            remote.press(.down)
            usleep(280_000)
        }
        XCTAssertTrue(landed, "Could not focus quick search term")
        remote.press(.select)

        let resultsHeader = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Resultados para")).firstMatch
        XCTAssertTrue(resultsHeader.waitForExistence(timeout: 20), "Search results header missing")
        XCTAssertTrue(app.buttons["search_result_card"].firstMatch.waitForExistence(timeout: 15), "Search result card missing")
        sleep(2)
        attachScreenshot(named: "03_Buscar_Resultados")

        focusFirstMatchingButton(identifier: "search_result_card")
        let epBtn = app.buttons["detail_episode_button"].firstMatch
        XCTAssertTrue(epBtn.waitForExistence(timeout: 20), "Detail episodes did not load")
        sleep(2)
        attachScreenshot(named: "04_Detalle")

        // Reselect Buscar tab -> verify pop-to-root
        moveToTabBarAndSelect(tabTitle: "Buscar")
        let returnedToSearchRoot = app.buttons["search_result_card"].firstMatch.waitForExistence(timeout: 10) || app.buttons["quick_term_Harem"].exists
        XCTAssertTrue(returnedToSearchRoot, "Reselecting Buscar did not pop to root")
        XCTAssertFalse(app.buttons["detail_episode_button"].exists, "Detail view stayed on Buscar stack")

        // Catalog tab
        moveToTabBarAndSelect(tabTitle: "Catálogo")
        XCTAssertTrue(app.buttons["catalog_media_card"].firstMatch.waitForExistence(timeout: 20), "Catalog cards did not load")
        sleep(2)
        attachScreenshot(named: "05_Catalogo")

        // Account / Login tab
        moveToTabBarAndSelect(tabTitle: "Cuenta")
        XCTAssertTrue(app.textFields["login_email_field"].waitForExistence(timeout: 10), "Login email field missing")
        XCTAssertTrue(app.secureTextFields["login_password_field"].exists, "Password field missing")
        XCTAssertTrue(app.buttons["login_submit_button"].exists, "Submit button missing")
        attachScreenshot(named: "06_Cuenta_Login")
    }

    private func moveToTabBarAndSelect(tabTitle: String) {
        for _ in 0..<5 {
            remote.press(.up)
            usleep(200_000)
        }
        let target = app.buttons[tabTitle].firstMatch
        for _ in 0..<8 {
            if target.exists && target.hasFocus {
                remote.press(.select)
                return
            }
            remote.press(.right)
            usleep(220_000)
        }
        for _ in 0..<8 {
            if target.exists && target.hasFocus {
                remote.press(.select)
                return
            }
            remote.press(.left)
            usleep(220_000)
        }
    }

    private func focusFirstMatchingButton(identifier: String) {
        let focused = app.buttons.matching(NSPredicate(format: "identifier == %@ AND hasFocus == 1", identifier)).firstMatch
        for _ in 0..<10 {
            if focused.exists {
                remote.press(.select)
                return
            }
            remote.press(.down)
            usleep(280_000)
        }
        XCTFail("Could not focus button '\(identifier)'")
    }

    private func focusAndSelectButton(_ target: XCUIElement) {
        let focusedQuery = app.buttons.matching(NSPredicate(format: "hasFocus == 1"))
        for _ in 0..<24 {
            if target.hasFocus {
                remote.press(.select)
                return
            }
            let current = focusedQuery.firstMatch
            guard current.exists else {
                remote.press(.down)
                usleep(200_000)
                continue
            }
            let cf = current.frame
            let tf = target.frame
            let dx = tf.midX - cf.midX
            let dy = tf.midY - cf.midY
            if abs(dy) > 28 {
                remote.press(dy > 0 ? .down : .up)
            } else if abs(dx) > 20 {
                remote.press(dx > 0 ? .right : .left)
            } else {
                remote.press(dx >= 0 ? .right : .left)
            }
            usleep(200_000)
        }
        XCTAssertTrue(target.hasFocus, "Failed to focus target button '\(target.label)'")
        remote.press(.select)
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
