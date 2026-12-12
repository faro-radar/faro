import XCTest

@testable import Runner

/// Runs inside the app: by then AppDelegate has finished launching.
final class RunnerTests: XCTestCase {
  func testTheVaultFolderIsExcludedFromBackups() throws {
    let folder = try XCTUnwrap(
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
    let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
    XCTAssertEqual(values.isExcludedFromBackup, true)
  }
}
