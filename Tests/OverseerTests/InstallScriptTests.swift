import XCTest

@testable import overseer

final class InstallScriptTests: XCTestCase {
  private var root: URL!

  override func setUpWithError() throws {
    root = FileManager.default.temporaryDirectory
      .appendingPathComponent("overseer-install-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    let setup = try runBash([
      "-c",
      #"""
      set -euo pipefail
      cd "$0"
      mkdir bin installed release home
      echo old >installed/overseer
      echo new >release/overseer
      cd release
      for arch in amd64 arm64; do tar -czf "overseer_9.9.9_darwin_$arch.tar.gz" overseer; done
      shasum -a 256 *.tar.gz >checksums.txt
      echo '{}' >checksums.txt.sigstore.json
      cat >../bin/curl <<'CURL'
      #!/bin/bash
      while [ $# -gt 0 ]; do
        case "$1" in
          -o) out="$2"; shift ;;
          https://*) url="$1" ;;
        esac
        shift
      done
      cp "${0%/*}/../release/${url##*/}" "$out"
      CURL
      chmod +x ../bin/curl
      """#,
      root.path,
    ])
    XCTAssertEqual(setup.exitCode, 0, setup.stderr)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: root)
  }

  func testSignatureAcceptedByMiseCosignIsInstalled() throws {
    try installMiseCosign(exitCode: 0)

    let output = try runInstaller()

    XCTAssertEqual(output.exitCode, 0, output.stderr)
    XCTAssertTrue(output.stdout.contains("checksums signature verified"), output.stdout)
    XCTAssertEqual(try installedBinary(), "new\n")
  }

  func testSignatureRejectedByMiseCosignKeepsTheInstalledBinary() throws {
    try installMiseCosign(exitCode: 1)

    let output = try runInstaller()

    XCTAssertEqual(output.exitCode, 1)
    XCTAssertTrue(output.stderr.contains("checksums signature verification failed"), output.stderr)
    XCTAssertEqual(try installedBinary(), "old\n")
  }

  func testMissingCosignIsReportedAndStillInstalls() throws {
    try assertInstallsWithoutSignatureCheck()
  }

  func testMiseCosignOwnedByAnotherAccountIsNotRun() throws {
    let directory = try makeMiseCosignDirectory()
    try FileManager.default.createSymbolicLink(
      atPath: directory.appendingPathComponent("cosign").path, withDestinationPath: "/usr/bin/true")

    try assertInstallsWithoutSignatureCheck()
  }

  func testMiseCosignIsNotRunAsRoot() throws {
    try installMiseCosign(exitCode: 0)
    try writeExecutable("#!/bin/bash\necho 0\n", to: root.appendingPathComponent("bin/id"))

    try assertInstallsWithoutSignatureCheck()
  }

  private func assertInstallsWithoutSignatureCheck(line: UInt = #line) throws {
    let output = try runInstaller()

    XCTAssertEqual(output.exitCode, 0, output.stderr, line: line)
    XCTAssertTrue(output.stderr.contains("signature check skipped"), output.stderr, line: line)
    XCTAssertFalse(output.stdout.contains("checksums signature verified"), output.stdout, line: line)
    XCTAssertEqual(try installedBinary(), "new\n", line: line)
  }

  private func makeMiseCosignDirectory() throws -> URL {
    let directory = root.appendingPathComponent("home/.local/share/mise/installs/cosign/latest", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func installMiseCosign(exitCode: Int) throws {
    let script = #"""
      #!/bin/bash
      issuer="https://token.actions.githubusercontent.com"
      identity="https://github.com/m7b-io/overseer/.github/workflows/release.yml@refs/tags/v9.9.9"
      [[ "$*" == "verify-blob --bundle "*"/checksums.txt.sigstore.json --certificate-oidc-issuer $issuer"\
      " --certificate-identity $identity "*"/checksums.txt" ]] || exit 2
      exit \#(exitCode)
      """#
    try writeExecutable(script, to: makeMiseCosignDirectory().appendingPathComponent("cosign"))
  }

  private func writeExecutable(_ script: String, to url: URL) throws {
    try script.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
  }

  private func installedBinary() throws -> String {
    try String(contentsOf: root.appendingPathComponent("installed/overseer"), encoding: .utf8)
  }

  private func runInstaller() throws -> CommandOutput {
    let script = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("install")
    return try runBash([script.path])
  }

  private func runBash(_ arguments: [String]) throws -> CommandOutput {
    try CommandRunner().run(
      program: "/bin/bash",
      arguments: arguments,
      timeout: 30,
      environment: [
        "PATH": "\(root.path)/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        "HOME": "\(root.path)/home",
        "TMPDIR": root.path,
        "OVERSEER_VERSION": "v9.9.9",
        "OVERSEER_INSTALL_DIR": "\(root.path)/installed",
      ]
    )
  }
}
