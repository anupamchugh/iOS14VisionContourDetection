# Repository Guidelines (Contour Lab, repository iOS14VisionContourDetection)

Contour Lab counts and measures objects in a photo with Vision (coins, any shape, surfboards), shows them on a RealityKit table, and lets the on-device model talk about the result without ever giving a number. iPhone and iPad, iOS 27. Bundle `com.anupamchugh.ContourLab`, version 2.0 (1) in `project.yml`. The repository name is from its 2020 origin as a `VNDetectContoursRequest` sample. This repository is public (MIT): write no private paths, account IDs, tokens or personal data into any file or commit message.

## Structure

- `project.yml` (XcodeGen) is the source of truth for `ContourLab.xcodeproj`, which is committed: after editing `project.yml` or adding, moving or deleting an app file, run `xcodegen generate` and commit the project with the change. Never hand-edit `project.pbxproj`.
- `ContourLabKit/` is a local Swift package (iOS and macOS 27) with all counting, measuring, 3D-scene and chat logic, and the only tests. `ContourLab/` is the SwiftUI app, the App Intent and the camera; the app target has no test target.
- `contourlab://import?mode=objects|surfboard&file=<name>` opens a picture Folio copied into the shared App Group `group.com.anupamchugh.alcor` (`Folio/Outbox/`), see `FolioImportLink.swift`. Keep the URL scheme, the App Group entitlement and that parser in step with Folio.
- `ContourLabKit/Sources/ContourLabMCP/` and `contourlab-mcp/` are the MCP server. Its tools and schemas are the YAML header of `docs/specs/contourlab-mcp.md`: change the header first, then the handler; `MCPServerTests` fails when they drift.
- `docs/beyond-coins.md` covers surfboard shooting, accuracy and next steps.

## Build and test

- Package tests run on the Mac, no simulator: `cd ContourLabKit && swift test`. Passing is Swift Testing's `Test run with N tests ... passed` line; quote N and the skipped count. `AskSessionTests` talks to the real on-device model and is skipped (`.enabled(if: modelIsAvailable)`) unless Apple Intelligence is on for this Mac, so say whether it ran.
- App build: `xcodebuild -project ContourLab.xcodeproj -scheme ContourLab -destination 'generic/platform=iOS Simulator' build`; passing is `** BUILD SUCCEEDED **`. (unverified on 10 Nov 2026)
- The iOS Simulator has no Apple Intelligence and cannot run `VNGenerateForegroundInstanceMaskRequest` (Busy background); say what ran on the Mac, the simulator and a device. A simulator run leases a device through Simlock (`simlock instructions`).

## Product rules

- Every number on screen comes from Vision. The model is told not to count, and `ModelText` drops any reply containing a digit; keep that filter on every model path, including the Ask chat and its read-only fact tools.
- The surfboard view measures and never rates a board.
- Sample images must have a known licence or be drawn in code (the Board sample is). The 2020 coin photo's source is not recorded, so do not reuse it elsewhere.

## Tasks

- No beads ledger: `bd --readonly where` here resolves to a home-level ledger that belongs to another app, so never file beads there for this repo.

## Commit and releases

- Subjects are plain sentences saying what the person now gets (`Drop stale contour results with a request generation guard`).
- No fastlane or App Store metadata in the repo. Signing, archiving for upload, TestFlight or App Store work runs only after the owner approves that exact action; run the `hidden-feature-gate` skill on any archive first.
