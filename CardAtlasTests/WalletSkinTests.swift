import XCTest
import UIKit
@testable import CardAtlas

final class WalletSkinTests: XCTestCase {
    private final class MockBackend: WalletAccessBackend, @unchecked Sendable {
        let backupRootURL: URL
        var isSimulated: Bool { true }
        var files: [String: Data] = [:]
        var failWriteLeaves: Set<String> = []
        var restoredWrites: [String: Data] = [:]
        var restoredRemovals: [String] = []

        init(backupRootURL: URL) {
            self.backupRootURL = backupRootURL
        }

        func accessStatus() -> WalletAccessStatus { .simulatorUnavailable }
        func setAccessRoute(_ route: WalletAccessRoute) {}
        func resetAccessState() {}
        func setCarrierFolder(_ url: URL) -> Bool { true }
        func accessLog() -> String { "" }

        func listDirectory(_ path: String) throws -> [String] {
            let prefix = path.hasSuffix("/") ? path : path + "/"
            var names = Set<String>()
            for key in files.keys where key.hasPrefix(prefix) {
                let tail = key.dropFirst(prefix.count)
                if let first = tail.split(separator: "/").first {
                    names.insert(String(first))
                }
            }
            return names.sorted()
        }

        func readFile(_ path: String, maxBytes: Int) -> Data? { files[path] }
        func fileExists(_ path: String) -> Bool {
            if files[path] != nil { return true }
            let prefix = path.hasSuffix("/") ? path : path + "/"
            return files.keys.contains { $0.hasPrefix(prefix) }
        }

        func writeFile(_ path: String, data: Data) throws {
            let leaf = (path as NSString).lastPathComponent
            if failWriteLeaves.contains(leaf) {
                throw WalletSkinError.io("Simulated failure on \(leaf)")
            }
            if let existing = files[path] {
                let backupFile = backupRootURL.appendingPathComponent("20261231-120000-000" + path)
                try FileManager.default.createDirectory(at: backupFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try existing.write(to: backupFile, options: .atomic)
            }
            files[path] = data
        }

        func deleteFile(_ path: String) throws { files[path] = nil }

        func restoreWriteFile(_ path: String, data: Data) throws {
            restoredWrites[path] = data
            files[path] = data
        }

        func restoreRemoveFile(_ path: String) throws {
            restoredRemovals.append(path)
            files[path] = nil
        }
    }

    func testCardFaceFilterAllowsPaymentAndTransit() {
        XCTAssertTrue(WalletConstants.isCardFace(passJSON: ["paymentInformation": [:]], hasCardFaceAsset: false))
        XCTAssertTrue(WalletConstants.isCardFace(passJSON: ["transitType": "PKTransitTypeRail"], hasCardFaceAsset: false))
        XCTAssertTrue(WalletConstants.isCardFace(passJSON: ["passTypeIdentifier": "paymentpass.com.apple.suica"], hasCardFaceAsset: false))
        XCTAssertTrue(WalletConstants.isCardFace(passJSON: nil, hasCardFaceAsset: true))
    }

    func testCardFaceFilterExcludesNonCards() {
        XCTAssertFalse(WalletConstants.isCardFace(passJSON: ["boardingPass": [:]], hasCardFaceAsset: true))
        XCTAssertFalse(WalletConstants.isCardFace(passJSON: ["eventTicket": [:]], hasCardFaceAsset: true))
        XCTAssertFalse(WalletConstants.isCardFace(passJSON: ["coupon": [:]], hasCardFaceAsset: true))
        XCTAssertFalse(WalletConstants.isCardFace(passJSON: ["passTypeIdentifier": "pass.com.example.car.key"], hasCardFaceAsset: true))
        XCTAssertFalse(WalletConstants.isCardFace(passJSON: nil, hasCardFaceAsset: false))
    }

    func testMetadataParsing() {
        let json: [String: Any] = [
            "organizationName": "JR East",
            "description": "Suica",
            "paymentInformation": ["primaryAccountNumberSuffix": "8842"],
        ]
        let meta = WalletConstants.parseMetadata(from: json)
        XCTAssertEqual(meta.name, "JR East")
        XCTAssertEqual(meta.description, "Suica")
        XCTAssertEqual(meta.suffix, "••8842")
    }

    func testApplySkinCreatesManifestBacksUpAndRestoresOriginal() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("wallet-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let backupRoot = tmp.appendingPathComponent("Backups", isDirectory: true)
        let stateDir = tmp.appendingPathComponent("State", isDirectory: true)

        let backend = MockBackend(backupRootURL: backupRoot)
        let store = WalletRecordStore(stateDirectoryURL: stateDir)
        let hash = "abc123def456"
        let dir = "\(WalletConstants.cardsRoot)/\(hash).pkpass"
        let original3x = Data("ORIG3X".utf8)
        backend.files["\(dir)/pass.json"] = try JSONSerialization.data(withJSONObject: [
            "organizationName": "Test Bank",
            "paymentInformation": ["primaryAccountNumberSuffix": "1234"],
        ])
        backend.files["\(dir)/cardBackgroundCombined@3x.png"] = original3x
        backend.files["\(WalletConstants.cardsRoot)/\(hash).cache/FrontFace"] = Data("CACHE".utf8)

        let engine = WalletSkinEngine(backend: backend, recordStore: store)
        let cards = try await engine.scanCards()
        XCTAssertEqual(cards.count, 1)
        let card = cards[0]

        let newPNG = Data("NEWPNG".utf8)
        let newPDF = Data("NEWPDF".utf8)
        let rec = WalletAppliedRecord(
            walletHash: card.hash,
            catalogCardID: "card-1",
            catalogCardTitle: "Suica Chiikawa",
            assetID: nil,
            clean: true,
            appliedAt: Date()
        )
        try await engine.applySkin(to: card, pngData: newPNG, pdfData: newPDF, sourceRecord: rec)

        XCTAssertEqual(backend.files["\(dir)/cardBackgroundCombined@3x.png"], newPNG)
        XCTAssertEqual(backend.files["\(dir)/cardBackgroundCombined@2x.png"], newPNG)
        XCTAssertEqual(backend.files["\(dir)/cardBackgroundCombined.pdf"], newPDF)
        XCTAssertNil(backend.files["\(WalletConstants.cardsRoot)/\(hash).cache/FrontFace"])
        let canRestore = await engine.canRestoreOriginal(for: card)
        XCTAssertTrue(canRestore)
        let savedRec = await engine.appliedRecord(for: card.hash)
        XCTAssertEqual(savedRec?.catalogCardID, "card-1")

        let restored = try await engine.restoreOriginal(for: card)
        XCTAssertEqual(restored.restoredFiles, ["cardBackgroundCombined@3x.png"])
        XCTAssertEqual(Set(restored.removedFiles), Set(["cardBackgroundCombined@2x.png", "cardBackgroundCombined.pdf"]))
        XCTAssertEqual(backend.files["\(dir)/cardBackgroundCombined@3x.png"], original3x)
        XCTAssertNil(backend.files["\(dir)/cardBackgroundCombined@2x.png"])
        XCTAssertNil(backend.files["\(dir)/cardBackgroundCombined.pdf"])
        let clearedRec = await engine.appliedRecord(for: card.hash)
        XCTAssertNil(clearedRec)
    }

    func testFailedFirstWriteRemovesManifest() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("wallet-fail-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let backend = MockBackend(backupRootURL: tmp.appendingPathComponent("Backups"))
        let store = WalletRecordStore(stateDirectoryURL: tmp.appendingPathComponent("State"))
        let hash = "failhash"
        let dir = "\(WalletConstants.cardsRoot)/\(hash).pkpass"
        backend.files["\(dir)/pass.json"] = Data("{}".utf8)
        backend.failWriteLeaves = ["cardBackgroundCombined@3x.png"]

        let card = WalletCard(hash: hash, directory: dir, name: "Fail Card", detail: "")
        let engine = WalletSkinEngine(backend: backend, recordStore: store)
        do {
            try await engine.applySkin(to: card, pngData: Data("P".utf8), pdfData: Data("D".utf8))
            XCTFail("Expected write failure")
        } catch {
            XCTAssertNil(store.loadManifest(for: hash))
        }
    }

    func testArtworkRendererProduces1536x969PNGAndPDF() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let source = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 800), format: format).image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 800))
        }
        XCTAssertTrue(WalletArtworkRenderer.needsCropHint(for: source))

        let assets = try WalletArtworkRenderer.prepareAssets(from: source)
        let decoded = try XCTUnwrap(UIImage(data: assets.pngData))
        XCTAssertEqual(decoded.size.width * decoded.scale, 1536, accuracy: 0.5)
        XCTAssertEqual(decoded.size.height * decoded.scale, 969, accuracy: 0.5)
        XCTAssertFalse(WalletArtworkRenderer.needsCropHint(for: decoded))

        let pdfDoc = try XCTUnwrap(CGPDFDocument(try XCTUnwrap(CGDataProvider(data: assets.pdfData as CFData))))
        XCTAssertEqual(pdfDoc.numberOfPages, 1)
    }

    func testAccessStatusDetectsHotdogSignatureMismatchAndConnectionFailure() {
        let mismatch = WalletAccessStatus(
            directAccess: false,
            worseQueryAvailable: false,
            worseQuerySupportedOS: false,
            appGroup: "group.example.1",
            hotdogCarrierState: 2,
            hotdogStatus: "connection failed: NSCocoaErrorDomain (4097) [siri=1 dev=0 proto=1 sb=0; the Siri Shortcuts service doesn't recognize this app's signature (see the line above)]",
            route: .auto,
            isSimulated: false
        )
        XCTAssertTrue(mismatch.hasHotdogSignatureMismatch)
        XCTAssertTrue(mismatch.hasHotdogConnectionFailure)
        XCTAssertFalse(mismatch.isHotdogReady)
        XCTAssertFalse(mismatch.isReady)
        XCTAssertEqual(mismatch.summary, String(localized: "wallet.status.summary_hotdog_signature"))

        let lost = WalletAccessStatus(
            directAccess: false,
            worseQueryAvailable: false,
            worseQuerySupportedOS: false,
            appGroup: nil,
            hotdogCarrierState: 2,
            hotdogStatus: "connection lost: interrupted",
            route: .preferHotdog,
            isSimulated: false
        )
        XCTAssertFalse(lost.hasHotdogSignatureMismatch)
        XCTAssertTrue(lost.hasHotdogConnectionFailure)
        XCTAssertFalse(lost.isReady)
        XCTAssertEqual(lost.summary, String(localized: "wallet.status.summary_hotdog_failed"))

        let wqStillWorks = WalletAccessStatus(
            directAccess: false,
            worseQueryAvailable: true,
            worseQuerySupportedOS: true,
            appGroup: "group.example.1",
            hotdogCarrierState: 2,
            hotdogStatus: "connection failed: NSCocoaErrorDomain (4097)",
            route: .auto,
            isSimulated: false
        )
        XCTAssertTrue(wqStillWorks.isReady)
        XCTAssertEqual(wqStillWorks.summary, String(localized: "wallet.status.summary_worse_query"))

        let wqOnlyUnavailable = WalletAccessStatus(
            directAccess: false,
            worseQueryAvailable: false,
            worseQuerySupportedOS: true,
            appGroup: "group.example.1",
            hotdogCarrierState: 2,
            hotdogStatus: "active (Carrier)",
            route: .worseQueryOnly,
            isSimulated: false
        )
        XCTAssertFalse(wqOnlyUnavailable.isReady)
        XCTAssertEqual(wqOnlyUnavailable.summary, String(localized: "wallet.status.summary_not_ready"))
    }
}
