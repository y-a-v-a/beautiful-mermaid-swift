// Ported from original/src/sequence/layout.ts
import Foundation
import ElkSwift

private enum _SEQ {
    static let padding: Double = 30
    static let actorGap: Double = 140
    static let actorHeight: Double = 40
    static let actorPadX: Double = 16
    static let headerGap: Double = 20
    static let messageRowHeight: Double = 40
    static let selfMessageHeight: Double = 30
    static let activationWidth: Double = 10
    static let blockPadX: Double = 10
    static let blockPadTop: Double = 40
    static let blockPadBottom: Double = 8
    static let blockHeaderExtra: Double = 28
    static let dividerExtra: Double = 24
    static let noteWidth: Double = 120
    static let notePadding: Double = 8
    static let noteGap: Double = 10
    static let nestedBlockInset: Double = 8
    static let messageLabelPadX: Double = 12
    static let selfMessageLoopWidth: Double = 30
}

private func _measure(_ text: String, _ fontSize: Double, _ fontWeight: Int) -> (width: Double, extraHeight: Double) {
    let metrics = original_src_text_metrics.measureMultilineText(text, fontSize: fontSize, fontWeight: fontWeight)
    return (metrics.width, Double(metrics.lines.count - 1) * metrics.lineHeight)
}

private func _measureLabel(_ text: String) -> (width: Double, extraHeight: Double) {
    _measure(text, original_src_styles.FONT_SIZES.edgeLabel, original_src_styles.FONT_WEIGHTS.edgeLabel)
}

public func layoutSequenceDiagram(
    _ diagram: SequenceDiagram,
    _ options: RenderOptions = RenderOptions()
) throws -> PositionedSequenceDiagram {
    try _layoutSequenceDiagramEntry(diagram, options)
}

private func _layoutSequenceDiagramEntry(
    _ diagram: SequenceDiagram,
    _ options: RenderOptions
) throws -> PositionedSequenceDiagram {
    _ = options

    if diagram.actors.isEmpty {
        return PositionedSequenceDiagram(
            width: 0,
            height: 0,
            actors: [],
            lifelines: [],
            messages: [],
            activations: [],
            blocks: [],
            notes: []
        )
    }

    let actorWidths = diagram.actors.map { actor in
        let label = _measure(
            actor.label,
            original_src_styles.FONT_SIZES.nodeLabel,
            original_src_styles.FONT_WEIGHTS.nodeLabel
        )
        return max(label.width + _SEQ.actorPadX * 2, 80)
    }

    var actorIndex: [String: Int] = [:]
    for i in 0..<diagram.actors.count {
        actorIndex[diagram.actors[i].id] = i
    }

    // actorGaps[i] is the distance between the lifelines of actors i and i + 1.
    var actorGaps = zip(actorWidths, actorWidths.dropFirst()).map { left, right in
        max(_SEQ.actorGap, (left + right) / 2 + 40)
    }
    for msg in diagram.messages {
        guard let from = actorIndex[msg.from], let to = actorIndex[msg.to], from != to else { continue }
        let spanned = min(from, to)..<max(from, to)
        let missing = _measureLabel(msg.label).width + _SEQ.messageLabelPadX * 2 - actorGaps[spanned].reduce(0, +)
        guard missing > 0 else { continue }
        for i in spanned {
            actorGaps[i] += missing / Double(spanned.count)
        }
    }

    var actorCenterX: [Double] = []
    var currentX = _SEQ.padding + actorWidths[0] / 2
    for i in 0..<diagram.actors.count {
        if i > 0 {
            currentX += actorGaps[i - 1]
        }
        actorCenterX.append(currentX)
    }

    let actorY = _SEQ.padding
    let actors: [PositionedSequenceActor] = diagram.actors.enumerated().map { idx, actor in
        PositionedSequenceActor(
            id: actor.id,
            label: actor.label,
            type: actor.type,
            x: actorCenterX[idx],
            y: actorY,
            width: actorWidths[idx],
            height: _SEQ.actorHeight
        )
    }

    // Walk the statements in source order. `nextLineY` is where the arrow of the next message goes;
    // `freeY` is where a note goes and `blockEndY` where a block closes, both below whatever was
    // placed last. `currentY` is the end of what was placed last, where an activation starts or ends.
    var nextLineY = actorY + _SEQ.actorHeight + _SEQ.headerGap
    var freeY = actorY + _SEQ.actorHeight + 4
    var blockEndY = nextLineY
    var contentBottom = nextLineY
    var currentY = actorY + _SEQ.actorHeight

    var messages: [PositionedSequenceMessage] = []
    var notes: [PositionedSequenceNote] = []
    var activations: [SequenceActivation] = []
    var activationStacks: [String: [(startY: Double, depth: Int)]] = [:]
    let nestingOffset = 4.0

    var openBlocks: [Int] = []
    var blockFrames: [Int: _BlockFrame] = [:]
    var lastDivider: (block: Int, divider: Int)?

    func startActivation(_ actorId: String, at y: Double) {
        let depth = activationStacks[actorId]?.count ?? 0
        activationStacks[actorId, default: []].append((startY: y, depth: depth))
    }

    func endActivation(_ actorId: String, at y: Double) {
        guard let start = activationStacks[actorId]?.popLast() else { return }
        activations.append(
            SequenceActivation(
                actorId: actorId,
                x: actorCenterX[actorIndex[actorId] ?? 0] - _SEQ.activationWidth / 2 + Double(start.depth) * nestingOffset,
                topY: start.startY,
                bottomY: y,
                width: _SEQ.activationWidth
            )
        )
    }

    for statement in diagram.statements {
        let precedingDivider = lastDivider
        lastDivider = nil

        switch statement {
        case let .message(index):
            guard index < diagram.messages.count else { continue }
            let msg = diagram.messages[index]
            let fromIdx = actorIndex[msg.from] ?? 0
            let toIdx = actorIndex[msg.to] ?? 0
            let isSelf = msg.from == msg.to
            let label = _measureLabel(msg.label)

            // Labels sit above the arrow, or beside the loop of a message to self.
            nextLineY += isSelf ? label.extraHeight / 2 : label.extraHeight

            let message = PositionedSequenceMessage(
                from: msg.from,
                to: msg.to,
                label: msg.label,
                lineStyle: msg.lineStyle,
                arrowHead: msg.arrowHead,
                x1: actorCenterX[fromIdx],
                x2: actorCenterX[toIdx],
                y: nextLineY,
                isSelf: isSelf
            )
            messages.append(message)

            for block in openBlocks {
                for actor in [fromIdx, toIdx] {
                    blockFrames[block]?.include(
                        left: actorCenterX[actor] - actorWidths[actor] / 2 - _SEQ.blockPadX,
                        right: actorCenterX[actor] + actorWidths[actor] / 2 + _SEQ.blockPadX
                    )
                }
            }
            if isSelf {
                for block in openBlocks {
                    blockFrames[block]?.include(
                        left: message.x1,
                        right: message.x1 + _SEQ.selfMessageLoopWidth + 8 + label.width + _SEQ.nestedBlockInset
                    )
                }
            }
            if let precedingDivider {
                let left = blockFrames[precedingDivider.block]?.left ?? 0
                let dividerLabel = diagram.blocks[precedingDivider.block].dividers[precedingDivider.divider].label
                if _dividerLabel(dividerLabel, at: left, overlaps: message) {
                    blockFrames[precedingDivider.block]?.dividerYs[precedingDivider.divider]? -= 8
                }
            }

            if msg.activate {
                startActivation(msg.to, at: nextLineY)
            }
            if msg.deactivate {
                endActivation(msg.from, at: nextLineY)
            }

            currentY = nextLineY
            let extent = isSelf ? _SEQ.selfMessageHeight + label.extraHeight / 2 : 0
            freeY = nextLineY + extent + 4
            blockEndY = nextLineY + extent + 20
            nextLineY += extent + _SEQ.messageRowHeight
            contentBottom = nextLineY

        case let .note(index):
            guard index < diagram.notes.count else { continue }
            let note = _positionNote(diagram.notes[index], y: freeY, actorIndex, actorCenterX, actorWidths)
            notes.append(note)
            for block in openBlocks {
                blockFrames[block]?.include(
                    left: note.x - _SEQ.nestedBlockInset,
                    right: note.x + note.width + _SEQ.nestedBlockInset
                )
            }
            let bottom = note.y + note.height
            currentY = bottom
            freeY = bottom + _SEQ.noteGap
            blockEndY = freeY
            nextLineY = max(nextLineY + note.height + 14, freeY + 20)
            contentBottom = max(contentBottom, freeY)

        case let .blockStart(index):
            guard index < diagram.blocks.count else { continue }
            openBlocks.append(index)
            if let precedingDivider, !diagram.blocks[precedingDivider.block].dividers[precedingDivider.divider].label.isEmpty {
                // The header would cover the divider's label.
                nextLineY += 14
            }
            nextLineY += _SEQ.blockHeaderExtra
            blockFrames[index] = _BlockFrame(top: nextLineY - _SEQ.blockPadTop)
            freeY = nextLineY - 16
            blockEndY = nextLineY - _SEQ.blockPadTop + _SEQ.blockHeaderExtra

        case let .blockDivider(index, divider):
            guard index < diagram.blocks.count, divider < diagram.blocks[index].dividers.count else { continue }
            nextLineY += _SEQ.dividerExtra
            blockFrames[index]?.dividerYs[divider] = nextLineY - 28
            lastDivider = (index, divider)
            freeY = nextLineY - 4
            blockEndY = nextLineY

        case let .blockEnd(index):
            guard index < diagram.blocks.count, var frame = blockFrames[index] else { continue }
            openBlocks.removeAll { $0 == index }
            // An empty block spans all actors.
            if frame.left > frame.right {
                frame.include(
                    left: actorCenterX[0] - actorWidths[0] / 2 - _SEQ.blockPadX,
                    right: actorCenterX[actors.count - 1] + actorWidths[actors.count - 1] / 2 + _SEQ.blockPadX
                )
            }
            frame.bottom = blockEndY
            blockFrames[index] = frame
            if let parent = openBlocks.last {
                blockFrames[parent]?.include(
                    left: frame.left - _SEQ.nestedBlockInset,
                    right: frame.right + _SEQ.nestedBlockInset
                )
            }
            freeY = frame.bottom + _SEQ.noteGap
            blockEndY = frame.bottom + _SEQ.nestedBlockInset
            nextLineY = max(nextLineY, frame.bottom + 20)
            contentBottom = max(contentBottom, freeY)

        case let .activate(actorId):
            startActivation(actorId, at: currentY)

        case let .deactivate(actorId):
            endActivation(actorId, at: currentY)
        }
    }

    for actor in diagram.actors {
        while activationStacks[actor.id]?.isEmpty == false {
            endActivation(actor.id, at: max(contentBottom - _SEQ.messageRowHeight / 2, currentY))
        }
    }

    let blocks: [PositionedSequenceBlock] = diagram.blocks.indices.compactMap { index in
        guard let frame = blockFrames[index] else { return nil }
        let block = diagram.blocks[index]
        return PositionedSequenceBlock(
            type: block.type,
            label: block.label,
            x: frame.left,
            y: frame.top,
            width: frame.right - frame.left,
            height: frame.bottom - frame.top,
            dividers: block.dividers.indices.compactMap { divider in
                frame.dividerYs[divider].map {
                    PositionedSequenceBlockDivider(y: $0, label: block.dividers[divider].label)
                }
            }
        )
    }

    let diagramBottom = contentBottom + _SEQ.padding

    var globalMinX = _SEQ.padding
    var globalMaxX = 0.0

    for actor in actors {
        globalMinX = min(globalMinX, actor.x - actor.width / 2)
        globalMaxX = max(globalMaxX, actor.x + actor.width / 2)
    }
    for block in blocks {
        globalMinX = min(globalMinX, block.x)
        globalMaxX = max(globalMaxX, block.x + block.width)
    }
    for note in notes {
        globalMinX = min(globalMinX, note.x)
        globalMaxX = max(globalMaxX, note.x + note.width)
    }
    for msg in messages where msg.isSelf {
        let labelPadding = 8.0
        let labelLeft = msg.x1 + _SEQ.selfMessageLoopWidth + labelPadding
        globalMaxX = max(globalMaxX, labelLeft + _measureLabel(msg.label).width + 8)
    }

    let shiftX = globalMinX < _SEQ.padding ? _SEQ.padding - globalMinX : 0

    var shiftedActors = actors
    var shiftedMessages = messages
    var shiftedActivations = activations
    var shiftedBlocks = blocks
    var shiftedNotes = notes

    if shiftX > 0 {
        for i in shiftedActors.indices {
            shiftedActors[i].x += shiftX
        }
        for i in shiftedMessages.indices {
            shiftedMessages[i].x1 += shiftX
            shiftedMessages[i].x2 += shiftX
        }
        for i in shiftedActivations.indices {
            shiftedActivations[i].x += shiftX
        }
        for i in shiftedBlocks.indices {
            shiftedBlocks[i].x += shiftX
        }
        for i in shiftedNotes.indices {
            shiftedNotes[i].x += shiftX
        }
        for i in actorCenterX.indices {
            actorCenterX[i] += shiftX
        }
    }

    let lifelines: [SequenceLifeline] = diagram.actors.enumerated().map { idx, actor in
        SequenceLifeline(
            actorId: actor.id,
            x: actorCenterX[idx],
            topY: actorY + _SEQ.actorHeight,
            bottomY: diagramBottom - _SEQ.padding
        )
    }

    let diagramWidth = globalMaxX + shiftX + _SEQ.padding
    let diagramHeight = diagramBottom

    return PositionedSequenceDiagram(
        width: max(diagramWidth, 200),
        height: max(diagramHeight, 100),
        actors: shiftedActors,
        lifelines: lifelines,
        messages: shiftedMessages,
        activations: shiftedActivations,
        blocks: shiftedBlocks,
        notes: shiftedNotes
    )
}

private struct _BlockFrame {
    var top: Double
    var bottom: Double = 0
    var left: Double = .infinity
    var right: Double = -.infinity
    var dividerYs: [Int: Double] = [:]

    init(top: Double) {
        self.top = top
    }

    mutating func include(left: Double, right: Double) {
        self.left = min(self.left, left)
        self.right = max(self.right, right)
    }
}

private func _dividerLabel(_ label: String, at blockLeft: Double, overlaps message: PositionedSequenceMessage) -> Bool {
    guard !label.isEmpty else { return false }
    let left = blockLeft + 8
    let right = left + _measureLabel("[\(label)]").width
    let messageLabelWidth = _measureLabel(message.label).width
    let messageLeft = message.isSelf
        ? message.x1 + 36
        : (message.x1 + message.x2) / 2 - messageLabelWidth / 2
    return right > messageLeft && left < messageLeft + messageLabelWidth
}

private func _positionNote(
    _ note: SequenceNote,
    y: Double,
    _ actorIndex: [String: Int],
    _ actorCenterX: [Double],
    _ actorWidths: [Double]
) -> PositionedSequenceNote {
    let lineCount = Double(note.text.components(separatedBy: "\n").count)
    let lineHeight = ceil(original_src_styles.FONT_SIZES.edgeLabel)
    let lineSpacing: Double = 4
    let height = lineCount * lineHeight + (lineCount - 1) * lineSpacing + _SEQ.notePadding * 2

    let first = actorIndex[note.actorIds.first ?? ""] ?? 0
    let last = actorIndex[note.actorIds.last ?? ""] ?? first
    let spanned = abs(actorCenterX[last] - actorCenterX[first])
    let width = max(_SEQ.noteWidth, _measureLabel(note.text).width + _SEQ.notePadding * 2)

    let x: Double
    switch note.position {
    case "left":
        x = actorCenterX[first] - actorWidths[first] / 2 - width - _SEQ.noteGap
    case "right":
        x = actorCenterX[first] + actorWidths[first] / 2 + _SEQ.noteGap
    default:
        x = min(actorCenterX[first], actorCenterX[last]) + spanned / 2 - width / 2
    }

    return PositionedSequenceNote(
        text: note.text,
        x: x,
        y: y,
        width: width,
        height: height,
        position: note.position,
        actors: note.actorIds
    )
}

open class original_src_sequence_layout {
    public init() {}

    public static let __elkVersion = ElkSwift.version

    public static func layoutSequenceDiagram(
        _ diagram: SequenceDiagram,
        _ options: RenderOptions = RenderOptions()
    ) throws -> PositionedSequenceDiagram {
        try _layoutSequenceDiagramEntry(diagram, options)
    }
}
