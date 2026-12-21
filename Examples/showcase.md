theme: Dark, 1
autoscale: true
slidenumbers: true
slide-count: true
footer: deckperfect · a Markdown presentation renderer in Swift

# deckperfect
## A slide rendering engine, written from scratch

---

![](assets/texture.png)

# From Markdown to PDF
## without going through HTML

---

# How it works

The layout happens **once**, natively.
The PDF is a *backend* over the same node tree, not a conversion.

```
Markdown ──► [Block] ──► Slide ──► Stylesheet ──► [SlideNode] ──► PDF
            parser      model     cascade        typesetting    CoreGraphics
```

Three mechanisms do the work: the cascade, optical spacing, autoscale.

---

# 1 · The cascade

Six booleans about the composition of the slide pick the style group.

| Attribute | Group it activates |
|:---|:---|
| `onlyHeaders` | `only-header` |
| `onlyQuote` | `only-quote` |
| `hasLeftImage` or `hasRightImage` | `split` |
| `hasFooter` | `has-footer` |
| `is4by3` | `4-by-3` |

Dotted keys such as `split.only-header` compose two contexts.
The groups are **partial**: they declare only the deltas against `base`.

---

![right](assets/texture.png)

# 2 · Optical spacing

The distance between two blocks is measured from the *baseline* of the last line of the first to the *cap-height* of the first line of the second — not between the boxes.

- the block is measured with CoreText
- `topToCapHeight` and `topToLastBaseline` are derived
- the rule gives the gap as a multiple of the font size

That is why changing the font does not break the vertical rhythm.

---

# 3 · Autoscale

[.code-highlight: 5-11]

```swift
func autoscale(area: CGRect, naturalHeight: CGFloat) -> CGFloat {
    var low: CGFloat = 0
    var high = naturalHeight

    while high - low > 1.0 {
        let mid = (high - low) * 0.5 + low
        let scale = mid / naturalHeight
        // every iteration redoes the whole layout pass
        if overflow(at: scale) <= 0 { low = mid }
        else                        { high = mid }
    }
    return low / naturalHeight
}
```

Factor `0.5`, tolerance `1 pt`.

---

> It is not a conversion: it is the same tree, laid out once
> and serialised into a different format.
-- Project note

---

# This slide should not fit

And yet it does, because autoscale finds the right factor by bisection.

- the binary search works on the total height, not on the font size
- every probe re-runs the whole layout pass
- blocks never grow past their natural height
- the spacing stays anchored to the typographic metrics
- so the vertical rhythm holds even at aggressive scales
- `uniform-column-scaling` makes every column share one factor
- otherwise each column shrinks on its own
- the result stays readable
- and no line is clipped
- this list is the proof

---

# Images

![](assets/picture_tall.jpg)

A portrait photo across the whole slide: the central band is what is left. Over it, the theme filter.

---

![](assets/picture_wide.jpg)

# Wide, across the whole slide

The crop is proportional and centred. The filter declared by the **Dark** theme applies to every background on its own: it is what keeps the text legible, with no contrast tweaking by hand.

---

![left](assets/picture_tall.jpg)

# Tall, in a split

A portrait image takes its half in full.
The slide moves to the `split` group: margins, size and leading change by themselves.

- `filtered` is the theme filter, implied here
- `original` takes it away
- `fit` shows the whole photo instead of filling

---

![left original](assets/picture_tall.jpg)
![right](assets/picture_wide.jpg)

# Two crops

`original` on the left, the theme filter on the right: that is what carries the text.

---

# Columns

[.column]

## On the left

The content splits on the `[.column]` marker.
Columns have **weights**, not fixed widths.

[.column]

## On the right

Each column is laid out on its own, then the groups align vertically with each other.

---

# Rich text

Text can be **strong**, *emphatic*, `monospaced`, ~~struck through~~ and carry [links](https://example.com).

1. ordered lists
2. numbered from the source
3. with indents taken from the theme

- bullet lists
  - nested with two spaces
    - to any depth

[^1]: Footnotes settle at the bottom of the content area, above the footer.

^ This is a presenter note: it only shows up with --notes.

---

## The end

### `swift run deckperfect Examples/showcase.md`
