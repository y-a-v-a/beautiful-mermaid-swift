# Changelog

## 2.0.1

### Fixed

- An edge between a node or subgraph and a subgraph next to it, inside the same subgraph, is drawn at its ends. It used to be moved away by the position of the subgraph around them, in flowcharts and state diagrams without a `direction`.

## 2.0.0

### Breaking changes

- `parseXYChart` and `renderXYChartAscii` now throw, so calls need `try`. A value that is not a number is an error. It used to be skipped, which moved the values after it to the wrong category.
- On macOS, images from `MermaidRenderer` and `MermaidImageRenderer` are upright. If you flipped them yourself, remove that.
- On macOS, `renderImage` with a `size` draws 2 pixels per point by default, as on iOS. It used to draw 1.
- `MermaidLayer.renderImage(scale:)` returns an image with the size of the diagram. It used to multiply that size by the scale. The number of pixels is `size * scale` on every screen.
- SVG output no longer loads Inter and JetBrains Mono from Google Fonts. Viewers that do not have these fonts show their system font.
- A diagram with subgraphs that takes longer than 30 seconds to lay out throws an error. It used to be drawn without its subgraphs.

### Fixed

- Flowcharts and state diagrams accept edges without spaces, nodes that are defined after their first use, ids with dots, repeated subgraph names and blocks without an `end`.
- Edges that cross the borders of nested subgraphs end at their nodes.
- Class diagrams accept arrows without spaces and one-line bodies. ER diagrams accept both orders of every cardinality, and quoted names.
- Messages, notes, blocks and activations of sequence diagrams no longer overlap or leave their block.
- XY charts no longer hang on a very narrow range or a value far outside the axis. ASCII charts no longer crash on a line with more values than categories.
- ASCII flowcharts can be deeper than 25 nodes and can have cycles inside subgraphs.
- Styles accept hexadecimal colors with 3, 4, 6 or 8 digits, `rgb()`, `rgba()` and the named CSS colors.
- `renderSVG` no longer writes broken values for the colors of the theme.
- `renderSVG` follows the `transparent` setting of the theme and the `layoutConfig` of the renderer.
- On macOS, `<b>` in labels is bold, and the `cgImage` of an image has its full resolution.

### Added

- `BMColor(css:)` reads the same color notations as styles.
- `FlowchartParserError` and `XYChartParserError` describe what is wrong with the source.
- `SequenceDiagram.statements` has the statements in source order.
