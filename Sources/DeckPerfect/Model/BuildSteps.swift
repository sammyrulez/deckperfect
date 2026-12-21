import Foundation

/// The build steps of a slide, computed as a pure transformation: step 0
/// reveals no list item, and every following item is a step of its own.
/// After the lists, and still in document order, every code block with more
/// than one highlight step adds one step for each step beyond the first.
/// Only `ListItem.isHidden` and `CodeBlock.highlightedLines` change, and
/// neither touches the metrics: the layout stays identical at every step.
extension Slide {
    private var listStepCount: Int {
        guard options.buildLists == true else { return 0 }
        return foreground.reduce(0) { total, block in
            if case .list(let list) = block { return total + list.items.count }
            return total
        }
    }

    /// Extra steps from the code blocks: one for each step beyond the first.
    private var codeStepCount: Int {
        foreground.reduce(0) { total, block in
            if case .code(let code) = block { return total + max(code.highlightSteps.count, 1) - 1 }
            return total
        }
    }

    /// How many steps the slide has, always at least 1.
    public var buildStepCount: Int { 1 + listStepCount + codeStepCount }

    /// The slide as it looks at the given step (0-based); out of range it clamps.
    public func atBuildStep(_ step: Int) -> Slide {
        let lists = listStepCount
        let code = codeStepCount
        guard lists + code > 0 else { return self }
        let clamped = min(max(step, 0), buildStepCount - 1)
        // Items still to reveal, consumed in document order
        // (columns included, like `Slide.foreground`).
        var visible = clamped
        // Code steps already walked, once the items have run out.
        var codeProgress = max(clamped - lists, 0)

        func apply(_ block: Block) -> Block {
            switch block {
            case .list(var list) where lists > 0:
                for index in list.items.indices {
                    list.items[index].isHidden = visible <= 0
                    if visible > 0 { visible -= 1 }
                }
                return .list(list)
            case .code(var code) where code.highlightSteps.count > 1:
                // The first step is already the one at codeProgress == 0; clamps at the last.
                let own = min(codeProgress, code.highlightSteps.count - 1)
                code.highlightedLines = code.highlightSteps[own]
                codeProgress -= own
                return .code(code)
            default:
                return block
            }
        }

        var out = self
        out.groups = groups.map { group in
            switch group {
            case .full(let blocks): return .full(blocks.map(apply))
            case .columns(let columns): return .columns(columns.map { $0.map(apply) })
            }
        }
        return out
    }
}
