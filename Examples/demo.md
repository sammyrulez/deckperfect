theme: Plain, 1
autoscale: true
slidenumbers: true
footer: deckperfect — demo

# A rendering engine
## in pure Swift

---

# Stylesheet cascade

The style group is chosen from **six booleans** about the composition of the slide.

- `onlyHeaders` → group `only-header`
- `onlyQuote` → group `only-quote`
- `hasLeftImage` or `hasRightImage` → group `split`
- `hasFooter`, `is4by3`

The dotted key `split.only-header` composes two contexts.

---

# Optical spacing

The distance between two blocks is measured from the *baseline* of the last line
of the first to the *cap-height* of the first line of the second — not between
the boxes.

1. the block is measured with CoreText
2. `topToCapHeight` and `topToLastBaseline` are derived
3. the rule gives the gap as a multiple of the font size

---

# Code

```swift
func autoscale(area: CGRect, naturalHeight: CGFloat) -> CGFloat {
    var low: CGFloat = 0
    var high = naturalHeight
    while high - low > 1.0 {
        let mid = (high - low) * 0.5 + low
        // every iteration redoes the whole layout pass
        if overflow(at: mid / naturalHeight) <= 0 { low = mid } else { high = mid }
    }
    return low / naturalHeight
}
```

---

> The layout happens once, natively.
> Every output format is a backend over the same tree.
-- Project note

---

# Table

| Group | Active when |
|:---|:---|
| `base` | always |
| `split` | there is a `left` or `right` image |
| `only-header` | the slide has headers only |
| `4-by-3` | the deck is in 4:3 |

^ This is a presenter note, visible only with --notes.

---

# Notes and ~~strikethrough~~

Text can be **strong**, *emphatic*, `monospaced` and carry [links](https://example.com).

[^1]: Footnotes sit at the bottom of the content area.

---

## The end
