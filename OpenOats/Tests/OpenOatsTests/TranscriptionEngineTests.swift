import XCTest
@testable import OpenOatsKit

@MainActor
final class TranscriptionEngineTests: XCTestCase {
    private func makeSettings() -> AppSettings {
        let suiteName = "com.openoats.tests.transcription-engine.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        let notesDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("OpenOatsTranscriptionEngineTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: notesDirectory, withIntermediateDirectories: true)

        let storage = AppSettingsStorage(
            defaults: defaults,
            secretStore: .ephemeral,
            defaultNotesDirectory: notesDirectory,
            runMigrations: false
        )
        return AppSettings(storage: storage)
    }

    func testQwen3SidecarNeedsSetupConfirmationBeforeFirstSuccessfulUse() {
        let settings = makeSettings()
        settings.transcriptionModel = .qwen3ASR17B
        settings.hasConfirmedQwen3AsrSidecarSetup = false

        let engine = TranscriptionEngine(transcriptStore: TranscriptStore(), settings: settings)

        XCTAssertTrue(engine.needsModelDownload)
    }

    func testQwen3SidecarSkipsSetupConfirmationAfterAcknowledgement() {
        let settings = makeSettings()
        settings.transcriptionModel = .qwen3ASR17B
        settings.hasConfirmedQwen3AsrSidecarSetup = true

        let engine = TranscriptionEngine(transcriptStore: TranscriptStore(), settings: settings)

        XCTAssertFalse(engine.needsModelDownload)
    }
}
