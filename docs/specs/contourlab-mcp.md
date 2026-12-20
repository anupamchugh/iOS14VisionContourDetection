---
id: contourlab-mcp
kind: mcp-server
status: implemented
version: 0.1.0
summary: "Read-only Vision tools from Contour Lab for any MCP client: count round things, measure shapes, outline a surfboard, trace contours, cut out a subject."
server:
  name: contourlab-mcp
  executable: contourlab-mcp
  swiftPackage: ContourLabKit
  transport: stdio
  platform: macOS 27
  readOnly: true
  # Every number a tool returns comes from Vision's requests and plain geometry on their results.
  # No model is asked to count or measure anything.
  numbersFrom: Vision
errors:
  # A failed call returns isError: true and one text block: {"error": {"code", "message", "tool"}}.
  # It carries no structuredContent, so it is never checked against a tool's output schema.
  - code: invalid_arguments
    when: The arguments break the tool's input schema, or give both or neither of the image inputs.
  - code: file_not_found
    when: image_path names a file that does not exist.
  - code: unreadable_image
    when: The file or the base64 data exists but is not a picture ImageIO can decode.
  - code: invalid_base64
    when: image_base64 is not valid base64.
  - code: model_unavailable
    when: Vision's foreground model failed or is not available on this Mac (background busy, foreground_mask).
  - code: no_subject
    when: foreground_mask found no foreground subject in the photo.
  - code: no_board
    when: board_outline found nothing that stands out from the floor.
  - code: board_too_short
    when: The typed board length is under 24 inches, so the nose and tail stations would overlap.
  - code: analysis_failed
    when: A Vision request failed for another reason.
definitions:
  # Shared pieces, repeated into each schema below through YAML anchors. The server never reads this key.
  imagePath: &imagePath
    type: string
    description: Path to a JPEG, PNG or HEIC file on this Mac. Give this or image_base64, not both.
  imageBase64: &imageBase64
    type: string
    description: The picture's file bytes, base64 encoded. Give this or image_path, not both.
  background: &background
    type: string
    enum: [plain, busy]
    default: plain
    description: plain separates objects by colour from a uniform background. busy uses Vision's foreground model, which suits a few objects on a patterned background and needs the model to run on this Mac.
  imageSize: &imageSize
    type: object
    description: The photo's size in pixels after its orientation is applied.
    properties:
      width: {type: integer, minimum: 1}
      height: {type: integer, minimum: 1}
    required: [width, height]
    additionalProperties: false
  point: &point
    type: object
    description: A point in pixels, origin at the top left.
    properties:
      x: {type: number}
      y: {type: number}
    required: [x, y]
    additionalProperties: false
  unitPoint: &unitPoint
    type: object
    description: A point from 0 to 1 on both axes, origin at the top left.
    properties:
      x: {type: number, minimum: 0, maximum: 1}
      y: {type: number, minimum: 0, maximum: 1}
    required: [x, y]
    additionalProperties: false
  unitBox: &unitBox
    type: object
    description: A rectangle from 0 to 1 on both axes, origin at the top left.
    properties:
      x: {type: number}
      y: {type: number}
      width: {type: number}
      height: {type: number}
    required: [x, y, width, height]
    additionalProperties: false
  unitLine: &unitLine
    type: object
    description: A line between two points from 0 to 1 on both axes, origin at the top left.
    properties:
      start: *unitPoint
      end: *unitPoint
    required: [start, end]
    additionalProperties: false
tools:
  - name: count_round_objects
    title: Count round objects
    description: Counts coins, fruit, pills, seeds and other round things on a plain background, one circle each even when they touch. Returns each circle's centre and radius in photo pixels, the size groups and Contour Lab's summary sentence. Every number comes from Vision.
    readOnly: true
    mapsTo:
      - ContourCounter
      - CircleFinder
      - BackgroundMask
      - SizeGrouping
      - SizeGroupNames
      - CountSummary
    input:
      type: object
      properties:
        image_path: *imagePath
        image_base64: *imageBase64
      additionalProperties: false
    output:
      type: object
      properties:
        count: {type: integer, minimum: 0}
        image: *imageSize
        circles:
          type: array
          description: One per counted object, in the order Vision's distance map found them.
          items:
            type: object
            properties:
              id: {type: integer, minimum: 0}
              centre: *point
              radius: {type: number, description: Pixels of the source photo.}
              box: *unitBox
              group: {type: integer, minimum: 0, description: Index into groups.}
            required: [id, centre, radius, box, group]
            additionalProperties: false
        groups:
          type: array
          description: Size groups, smallest first. A new group starts where an object is 8% wider than the previous one.
          items:
            type: object
            properties:
              index: {type: integer, minimum: 0}
              name: {type: string, description: "same size, smaller size, larger size, smallest size, size 3, largest size and so on."}
              count: {type: integer, minimum: 1}
              mean_diameter: {type: number, description: Pixels of the source photo.}
            required: [index, name, count, mean_diameter]
            additionalProperties: false
        summary: {type: string, description: "One sentence, for example: Found 51 round objects in 3 size groups (1, 7, and 43)."}
      required: [count, image, circles, groups, summary]
      additionalProperties: false
  - name: measure_shapes
    title: Measure shapes
    description: Counts objects of any shape on a plain or busy background (screws, keys, leaves) and measures each one's length, width and roundness. Objects that touch count as one. With a reference coin lying in the photo, lengths also come in centimetres.
    readOnly: true
    mapsTo:
      - ShapeCounter
      - MeasuredShape
      - ShapeSummary
      - ShapeResult
      - BackgroundMask
      - ForegroundMask
      - ReferenceCoin
      - ReferenceScale
    input:
      type: object
      properties:
        image_path: *imagePath
        image_base64: *imageBase64
        background: *background
        reference:
          type: object
          description: Names the object that is a coin of known size, so lengths can be given in centimetres. Only true for objects lying flat at the coin's distance, shot from straight above.
          properties:
            object_id: {type: integer, minimum: 0, description: The id of the coin in a first call's objects.}
            coin:
              type: string
              enum: [euro1, euro2, usQuarter, rupee10]
              description: "euro1 is 23.25 mm, euro2 25.75 mm, usQuarter 24.26 mm, rupee10 27 mm across."
          required: [object_id, coin]
          additionalProperties: false
      additionalProperties: false
    output:
      type: object
      properties:
        count: {type: integer, minimum: 0}
        image: *imageSize
        objects:
          type: array
          items:
            type: object
            properties:
              id: {type: integer, minimum: 0}
              class:
                type: string
                enum: [long, round, compact]
                description: long is at least 2.5 times longer than wide. round has roundness of 0.85 or more. compact is everything else.
              length: {type: number, description: Greatest extent in pixels (the maximum Feret diameter of the convex hull).}
              width: {type: number, description: Narrowest extent in pixels (the minimum Feret diameter).}
              roundness: {type: number, minimum: 0, description: "4 x area / (pi x length squared): 1 for a disc, about 0.64 for a square, near 0 for a rod."}
              area: {type: number, description: "Pixels of the source photo, holes included."}
              length_cm: {type: number, description: Only when a reference coin is given.}
              width_cm: {type: number, description: Only when a reference coin is given.}
              box: *unitBox
              length_line: *unitLine
            required: [id, class, length, width, roundness, area, box, length_line]
            additionalProperties: false
        class_counts:
          type: object
          properties:
            long: {type: integer, minimum: 0}
            round: {type: integer, minimum: 0}
            compact: {type: integer, minimum: 0}
          required: [long, round, compact]
          additionalProperties: false
        scale:
          type: object
          description: Present only when a reference coin is given.
          properties:
            millimetres_per_pixel: {type: number}
            coin: {type: string}
            object_id: {type: integer}
          required: [millimetres_per_pixel, coin, object_id]
          additionalProperties: false
        summary: {type: string, description: "One sentence, for example: Found 7 objects: 4 long, 1 round, 2 compact."}
      required: [count, image, objects, class_counts, summary]
      additionalProperties: false
  - name: board_outline
    title: Surfboard outline
    description: Measures a surfboard lying on the floor, photographed from straight above, scaled from the board's own length. Returns the wide point, the nose and tail widths 12 inches from each end, and the outline. It measures and never rates a board.
    readOnly: true
    mapsTo:
      - BoardOutline
      - BoardLength
      - ScaleSource
      - ShapeCounter
    input:
      type: object
      properties:
        image_path: *imagePath
        image_base64: *imageBase64
        length:
          type: string
          description: "The board's length as stamped on the stringer, such as 6'2\" or 74\". Give this or length_mm, not both."
        length_mm: {type: number, minimum: 1, description: "The board's length in millimetres. Give this or length, not both."}
        swap_ends:
          type: boolean
          default: false
          description: Swaps nose and tail. The narrower, more pointed end is taken as the nose, which a round-nosed longboard with a pin tail can fool.
        background: *background
      additionalProperties: false
    output:
      type: object
      properties:
        length_mm: {type: number}
        wide_width_mm: {type: number}
        wide_point_from_centre_mm: {type: number, description: "Positive is towards the nose (ahead of centre), negative towards the tail."}
        nose_width_mm: {type: number, description: Width 12 inches (304.8 mm) from the nose tip.}
        tail_width_mm: {type: number, description: Width 12 inches from the tail.}
        formatted:
          type: object
          description: The same measures as a shaper writes them.
          properties:
            length: {type: string, description: "For example 6'2\""}
            wide_width: {type: string, description: "Inches to the nearest eighth, for example 19 ⅛\""}
            nose_width: {type: string}
            tail_width: {type: string}
          required: [length, wide_width, nose_width, tail_width]
          additionalProperties: false
        other_objects: {type: integer, minimum: 0, description: Smaller objects left out because the largest is the board.}
        note: {type: string, description: Present when other objects were left out.}
        half_curve:
          type: array
          description: Half the width at 61 even steps from nose to tail, in millimetres.
          items:
            type: object
            properties:
              from_nose_mm: {type: number}
              half_width_mm: {type: number}
            required: [from_nose_mm, half_width_mm]
            additionalProperties: false
        outline:
          type: array
          description: The board's edge, nose to tail along one rail and back along the other.
          items: *unitPoint
        nose: *unitPoint
        tail: *unitPoint
        lines:
          type: object
          properties:
            wide: *unitLine
            nose: *unitLine
            tail: *unitLine
          required: [wide, nose, tail]
          additionalProperties: false
      required: [length_mm, wide_width_mm, wide_point_from_centre_mm, nose_width_mm, tail_width_mm, formatted, other_objects, half_curve, outline, nose, tail, lines]
      additionalProperties: false
  - name: trace_contours
    title: Trace contours
    description: Traces the outline of each object or subject as a simplified closed path. Built so a drawing app can turn a photo of a flower into petal outlines. Each contour has its points, an SVG path, its centroid and the mean colour inside it.
    readOnly: true
    mapsTo:
      - ShapeCounter
      - ShapeResult
      - PathSimplifier
      - BackgroundMask
      - ForegroundMask
    input:
      type: object
      properties:
        image_path: *imagePath
        image_base64: *imageBase64
        background: *background
        tolerance:
          type: number
          minimum: 0
          maximum: 0.05
          default: 0.004
          description: How far a simplified path may stray from Vision's outline, as a fraction of the photo's longer side. 0 keeps every point.
        min_area:
          type: number
          minimum: 0
          maximum: 1
          default: 0.0005
          description: Smallest contour kept, as a fraction of the photo's area.
      additionalProperties: false
    output:
      type: object
      properties:
        image: *imageSize
        contours:
          type: array
          description: Largest first.
          items:
            type: object
            properties:
              id: {type: integer, minimum: 0}
              closed:
                type: boolean
                description: Always true. The first point is not repeated at the end.
              points:
                type: array
                description: Pairs of [x, y] from 0 to 1 on both axes, origin at the top left, in order around the outline.
                minItems: 3
                items:
                  type: array
                  minItems: 2
                  maxItems: 2
                  items: {type: number}
              svg_path: {type: string, description: "M x y L x y ... Z in the same 0 to 1 units."}
              area_fraction: {type: number, minimum: 0, maximum: 1, description: The contour's area as a fraction of the photo's area.}
              centroid: *unitPoint
              box: *unitBox
              mean_colour: {type: string, description: "Average colour of the photo inside the contour, as #RRGGBB."}
            required: [id, closed, points, svg_path, area_fraction, centroid, box, mean_colour]
            additionalProperties: false
      required: [image, contours]
      additionalProperties: false
  - name: foreground_mask
    title: Foreground cut-out
    description: Lifts the photo's foreground subjects out with Vision's subject model and returns them as a transparent PNG at the photo's own size, as an image block. Needs the model to run on this Mac.
    readOnly: true
    needsModel: true
    mapsTo:
      - ForegroundMask
    input:
      type: object
      properties:
        image_path: *imagePath
        image_base64: *imageBase64
        crop_to_subject:
          type: boolean
          default: false
          description: Crop the PNG to the subjects' extent instead of keeping the photo's size.
      additionalProperties: false
    output:
      type: object
      description: The PNG itself is the result's image block. This describes it.
      properties:
        image: *imageSize
        png:
          type: object
          properties:
            width: {type: integer, minimum: 1}
            height: {type: integer, minimum: 1}
            bytes: {type: integer, minimum: 1}
            mime_type: {type: string, enum: [image/png]}
          required: [width, height, bytes, mime_type]
          additionalProperties: false
        cropped: {type: boolean}
        opaque_fraction: {type: number, minimum: 0, maximum: 1, description: The share of the PNG's pixels that are part of a subject.}
      required: [image, png, cropped, opaque_fraction]
      additionalProperties: false
---

# Contour Lab MCP

`contourlab-mcp` serves Contour Lab's Vision tools to any MCP client over stdio. A client hands it a photo (a file path or base64) and gets back counts, measures, outlines and cut-outs it can use or draw. It is a Swift executable in the `ContourLabKit` package, built on the official [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk).

The header above is the contract. The server reads its tool list and its input and output schemas from that header when it starts, checks every call's arguments against the input schema, and the tests check every result against the output schema. Change a tool here first; the code follows.

## Tools

| Tool | Gives | Built on |
|---|---|---|
| `count_round_objects` | Count, circles (centre, radius), size groups, summary sentence | `ContourCounter`, `CircleFinder`, `CountSummary` |
| `measure_shapes` | Per object length, width, roundness, class `long` / `round` / `compact`; centimetres with a reference coin | `ShapeCounter`, `ReferenceScale` |
| `board_outline` | A surfboard's length, wide point, nose and tail widths, outline | `BoardOutline`, `BoardLength` |
| `trace_contours` | Simplified closed paths, SVG paths, centroids, mean colours | `ShapeCounter`, `PathSimplifier` |
| `foreground_mask` | A transparent PNG cut-out of the subjects | `ForegroundMask.cutOut` |

All five are read-only: they read the one image you name and write nothing. Pixel values are pixels of the photo after its orientation is applied. Normalised values run 0 to 1 with the origin at the top left, as the app draws them.

## Numbers come from Vision

The app's rule holds here: no number comes from a model. Counts, radii, lengths and widths come from `VNDetectContoursRequest`, `VNGenerateForegroundInstanceMaskRequest` and geometry on their results. The summary sentences are the ones the app shows. The server contains no language model and sends none of its output through one. A client that adds a model of its own must keep the same rule: let it describe, never count.

## Errors

A failed call returns `isError: true` and one text block with `{"error": {"code", "message", "tool"}}`. The codes are the ones in the header's `errors` list, and a test keeps the list and the Swift enum the same. A missing file is `file_not_found`; a file that is not a picture is `unreadable_image`; asking for both or neither of `image_path` and `image_base64` is `invalid_arguments`. Failures that are the caller's input never throw a protocol error, so a model reading the result can fix the call and retry.

## Run it

```bash
cd ContourLabKit
swift build -c release --product contourlab-mcp
.build/release/contourlab-mcp        # speaks MCP on stdin and stdout
```

Keep `contourlab-mcp` next to its `ContourLabKit_ContourLabMCP.bundle`: the bundle holds the spec header the server reads. Registering it with Amp or Claude is in the [README](../../README.md#mcp-server).

## Petal: the plan

Petal is a Studio agent that paints a flower and saves a transparent print. Its prototype is a browser page: it draws an edge guide over a chosen photo with a pixel filter, and the person traces, colours and erases by hand. The guide is raw edge strength, so it knows nothing about where the flower is, how many petals it has or what colour they are. Contour Lab's tools give it that.

**Calls.** For one photo Petal makes two calls and no others.

1. `trace_contours` with `{"image_path": …, "background": "busy", "tolerance": 0.004}`. The result's largest contour is the flower's silhouette; any others are leaves, a second bloom or a bee, kept or dropped by `area_fraction`. Each contour carries its centroid and `mean_colour`.
2. `foreground_mask` with `{"image_path": …, "crop_to_subject": true}`. The PNG block is the flower on a transparent background. It becomes the print's base layer, and what the person paints sits over it.

If `model_unavailable` comes back, Petal retries `trace_contours` with `"background": "plain"`, tells the person the photo needs a plain backdrop, and skips the cut-out. Any other typed error is shown in its message.

**Petal shapes.** Petal works on the silhouette's points and needs nothing else from the server.

1. Convert the points to pixels with `image.width` and `image.height`, so a turn means the same on both axes.
2. Walk around the centroid and record the radius at each of 360 angles. A petal tip is a peak in that radius and the notch between two petals is a trough. Smooth first, then keep peaks that rise at least 10% of the mean radius above the troughs on both sides, so a ragged edge does not make extra petals.
3. The petal count is the number of kept peaks. Each petal is the stretch of outline from one trough to the next. Close it with a line through the centroid and fit a smooth curve (Catmull-Rom to Bézier) so the person can fill and edit it as one shape.

The petal count is geometry on Vision's outline, so it is a number the app can state. A model may name the flower; it never supplies the count.

**Symmetry.** Test turning symmetry by comparing the radius profile with itself turned by 360 / n degrees for each n that divides the petal count; the best fit is the symmetry order when it matches within 8% of the mean radius. Petal then offers two looks: *as photographed*, and *tidy*, which averages the petals into one and repeats it n times around the centroid. A mirror axis is tested the same way, flipping the profile instead of turning it. When nothing fits, Petal says the flower is irregular and offers only *as photographed*.

**Colour from the photo.** `mean_colour` seeds the palette. For each petal Petal reads three more colours from the photo itself, at 25%, 55% and 85% of the way from the centroid to the tip along the petal's middle, and paints a gradient from them. The photo's pixels stay in Petal; the server returns outlines and colours it has already read, not the image.

**What the print is.** The transparent print is the cut-out from `foreground_mask`, or, when the person chose *tidy*, the petal shapes filled with their gradients on a transparent canvas, saved as PNG. Only the person's chosen destination is written.

**Not in this version.** Inner petal lines (the veins and overlaps inside the silhouette), several flowers in one photo painted as separate prints, and a side-on or macro photo whose silhouette hides the petals. Inner lines would be a `source: photo` option on `trace_contours` that runs `VNDetectContoursRequest` on the photo's own tones, added to the header first.

## Pattern: an app's spec declares its MCP tools

This is the pattern behind this file. Other apps can copy it (Wearover's Vision animal detection, Breakline's poses): keep one Markdown spec per app MCP, and keep the server in step with a test.

1. **The header is the contract.** The spec's YAML front matter lists the server (`name`, `transport`, `readOnly`, `numbersFrom`), its `errors`, and its `tools`. Each tool has a `name`, a `description`, an `input` and an `output` JSON Schema, and `mapsTo`, the app types it is built on. Shared schema pieces live under `definitions` and are reused through YAML anchors, so every schema stays plain JSON Schema with no `$ref`. Avoid `oneOf`, `anyOf` and `allOf` at the top of an input schema, which some clients refuse; say "give this or that" in the description and check it in code.
2. **The server reads the header.** The Markdown file sits in the app's docs and is symlinked into the server target as a resource. At start the server parses the header, serves its tools from it, and checks each call's arguments against the input schema. There is no second copy of a schema to forget.
3. **The tests hold the code to it.** One test file does five checks:
   - the tool names in the header equal the names the server has a handler for;
   - the error codes in the header equal the Swift error enum;
   - every `mapsTo` name is declared in the app's source (so a renamed type fails the test);
   - each tool, called on a fixture, returns a result that validates against its `output` schema;
   - a call with an argument the input schema forbids is refused.
   A small JSON Schema checker (`type`, `properties`, `required`, `items`, `enum`, bounds, `additionalProperties`) is enough for this; it is the server's `SchemaCheck`.
4. **Add a tool in this order.** Edit the header, add the handler, run the tests. A tool in the header with no handler fails, a handler with no tool fails, and a result that drifts from its schema fails.
5. **Keep the app's rule.** Say in the header what the numbers come from (`numbersFrom`), and keep a model out of any value a tool returns.

To adopt it in another app: copy `docs/specs/contourlab-mcp.md`'s header layout, the server target's `ToolSpec` (header parser), `SchemaCheck` and `ToolError` files, and the `SpecTests` file; replace the tools and handlers.

## Tests

`ContourLabKitTests/MCPServerTests.swift` runs the cases below on the Mac with `swift test`.

- The tool list and schemas the server serves are the header's, and every handler's result validates against its output schema.
- `docs/coins-original.jpg` gives 51 through `count_round_objects`.
- The photo panel of `docs/shapes-as-round.png` (screws, a key, leaves and a washer; the file is an app screenshot, so the test crops to the photo) gives 7 objects through `measure_shapes`.
- `trace_contours` returns closed paths.
- Every tool refuses a missing file with `file_not_found`.
- A client that starts the built executable over stdio lists the same tools and counts the same 51 coins.
