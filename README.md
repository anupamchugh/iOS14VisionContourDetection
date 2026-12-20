# Contour Lab

Count round things in a photo — coins, fruit, pills, seeds — on the iPhone, with Apple's Vision framework.

| Before | After: 51 coins found |
|---|---|
| ![A photo of euro coins on a grey sheet](docs/coins-original.jpg) | ![The same photo with a circle around each of the 51 coins](docs/coins-counted.jpg) |

<img src="docs/app-screenshot.png" width="320" alt="Contour Lab on an iOS 27.1 simulator showing 51 coins counted">

This repo started in 2020 as a sample for [VNDetectContoursRequest](https://developer.apple.com/documentation/vision/vndetectcontoursrequest) that drew every contour Vision found. Contour Lab turns it into a counter.

## How it counts

1. **Separate objects from the background.** `BackgroundMask` reads the background colour from the photo's border and marks every pixel that differs from it. Holes inside an object, like a shiny highlight, are filled.
2. **Outline them.** Vision's `VNDetectContoursRequest` draws the outlines of the object areas (the thin white lines in the app).
3. **Split touching objects.** Coins that touch make one outline. `CircleFinder` measures how far each object pixel is from the background; the centre of a round object is the farthest point, so each peak is one object and its height is the radius. Circles that cut deep into others (the shadow between two coins) are dropped.
4. **Say what was found.** `CountSummary` writes one sentence from those numbers, for example *"Found 51 round objects in 2 size groups (7 and 44)."*

Works best with a plain background that differs in colour from the objects, and with objects that are roughly round.

## Any shape

Pick **Leaves** or **Anything** on the start screen to count things that aren't round, such as screws, keys or leaves. Each separate area is one object. For each object the app reports:

- **Length:** its greatest extent, drawn as a dashed line.
- **Width:** its narrowest extent.
- **Roundness:** 4·area ÷ (π·length²). That is 1 for a disc, about 0.64 for a square and near 0 for a rod.

From those numbers each object is called long, round or compact. The objects are numbered on the photo and listed in a table. Lengths are in photo pixels; lay a coin beside the objects and pick it as the reference coin (1 €, 2 €, US quarter or ₹10) to get centimetres. Length and width come from the object's convex hull, so they don't change when the object is turned. Objects that touch count as one.

| Round things: 37 circles, wrong | Any shape: 7 objects, right |
|---|---|
| <img src="docs/shapes-as-round.png" width="300" alt="Screws, a key, leaves and a washer misread as 37 circles"> | <img src="docs/shapes-any-shape.png" width="300" alt="The same picture read as 7 objects: 4 long, 1 round, 2 compact, each with its length drawn"> |

On a **busy background**, turn on *Busy background*. The colour mask is then replaced with Vision's `VNGenerateForegroundInstanceMaskRequest`, the model that lifts a subject out of a photo. It finds a photo's main subjects, so it suits a few objects better than a heap of coins. The model runs on devices and on the Mac (it passes the tests there), but not in the iOS Simulator, where the app says so.

## Surfboards

Pick **Surfboard**, photograph a board lying on the floor from straight above, and type its length (`6'2"`). The app draws the outline and reports the length, the wide point and how far it sits ahead of or behind centre, and the widths 12 inches from the nose and the tail, in your locale's units with inches alongside. It measures; it doesn't rate boards. One photo can't give thickness, rocker or volume. How to shoot it and how accurate it is: [docs/beyond-coins.md](docs/beyond-coins.md#surfboards).

<img src="docs/surfboard.png" width="300" alt="A 6'2 shortboard outlined with its nose, wide point and tail widths labelled">

The **Board** sample is drawn in code, so there is no photo licence to track.

## 3D table

On the Coins result, switch to **3D** and each counted object becomes a token on a table you can drag to turn. Each token keeps its place and relative size from the photo and is tinted with its average colour. It's built with RealityKit's `RealityView` and works in the simulator. The scale is relative: without a reference object it isn't real-world size.

| Photo | 3D |
|---|---|
| <img src="docs/view-photo.png" width="300" alt="The photo view with 51 coins circled"> | <img src="docs/view-3d.png" width="300" alt="The 3D view with 51 coin-coloured tokens on a table"> |

What else Vision, ARKit and RealityKit could add, and what comes next, is in [docs/beyond-coins.md](docs/beyond-coins.md).

## Apple Intelligence and Siri

- **Guess first, then ask.** Coins, Leaves and Anything open with the count hidden: guess how many, or skip, and Vision reveals the count and the circles. The best miss for each kind is kept on the device. Each result then has an *Ask* button: a chat with the on-device model, which sees the photo and can read Vision's results through two read-only Foundation Models tools (the count summary plus the size groups, the object table, or the board widths). A reply containing a digit is dropped, so every number on screen still comes from Vision. `swift test` runs the chat against the real on-device model on a Mac with Apple Intelligence on (the iOS Simulator doesn't have it) and checks that a reply coaxed into giving a count is dropped.

- **On-device model (iOS 27).** When Apple Intelligence is available, the app shows the photo to the on-device model with Foundation Models' `Attachment` and asks what the objects are. The model never counts: it's told not to, any reply containing a digit is dropped, and the number on screen always comes from Vision.
- **Siri and Shortcuts.** `CountObjectsIntent` counts the objects in a photo without opening the app. Say *"Count objects with Contour Lab"*, or use it in a shortcut or on the Action button.

## MCP server

`contourlab-mcp` serves the same Vision tools to any MCP client (Amp, Claude, an app's own agent) over stdio. It is read-only: each tool reads the one picture you name, as a file path or base64, and returns numbers from Vision.

| Tool | Gives |
|---|---|
| `count_round_objects` | The count, each circle's centre and radius, size groups and the summary sentence |
| `measure_shapes` | Each object's length, width and roundness, called `long`, `round` or `compact`; centimetres with a reference coin |
| `board_outline` | A surfboard's wide point, nose and tail widths and outline, from its typed length |
| `trace_contours` | Each object's outline as a simplified closed path, with its centroid and mean colour, for apps that draw over a photo |
| `foreground_mask` | A transparent PNG cut-out of the photo's subjects |

The tools, their schemas and the plan for using them from Petal are declared in [docs/specs/contourlab-mcp.md](docs/specs/contourlab-mcp.md), and `swift test` fails if the server drifts from that file. Build it on a Mac with Xcode 27:

```bash
cd ContourLabKit
swift build -c release --product contourlab-mcp
```

Register the built binary (use its absolute path; keep `ContourLabKit_ContourLabMCP.bundle` next to it). For Amp, add it to `amp.mcpServers` in your Amp settings; for Claude Code, add it to a project's `.mcp.json` or run `claude mcp add`:

```json
{
  "mcpServers": {
    "contourlab": {
      "command": "/path/to/iOS14VisionContourDetection/ContourLabKit/.build/release/contourlab-mcp",
      "args": []
    }
  }
}
```

```bash
claude mcp add contourlab -- /path/to/iOS14VisionContourDetection/ContourLabKit/.build/release/contourlab-mcp
```

In Amp's settings the same entry sits under the key `"amp.mcpServers"` instead of `"mcpServers"`. A tool failure comes back as a typed error (`file_not_found`, `unreadable_image` and so on, listed in the spec), not a crash.

## Run it

```bash
brew install xcodegen
xcodegen generate
open ContourLab.xcodeproj
```

Requires Xcode 27 and iOS 27 or later. The on-device model needs a device with Apple Intelligence.

Run the counter's tests on the Mac (Vision runs on macOS too):

```bash
cd ContourLabKit && swift test
```

## Layout

| Path | What |
|---|---|
| `ContourLabKit/` | The counter as a Swift package: `BackgroundMask`, `ForegroundMask`, `CircleFinder`, `ContourCounter`, `ShapeCounter`, `ShapeMetrics`, `CountSummary`, `ColorSampler` plus `TableScene` for 3D, `BoardOutline`, and `AskSession` with its read-only `FactTool`s, with tests |
| `ContourLabKit/Sources/ContourLabMCP/`, `contourlab-mcp/` | The MCP server: its tool handlers, and the executable that serves them. Tool schemas are read from `docs/specs/contourlab-mcp.md` |
| `ContourLab/` | The SwiftUI app, the RealityKit table, the on-device model note and the App Intent |
| `project.yml` | XcodeGen project for iPhone and iPad |

## Licence

Code: MIT, see [LICENSE](LICENSE). The coin photo has been in this repo since 2020 and its original source isn't recorded; replace it before reusing it elsewhere.
