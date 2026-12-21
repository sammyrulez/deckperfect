theme: Dark, 1
slidenumbers: true

![](assets/texture.png)

# Full-page background

---

![left](assets/texture.png)

# Split

When there is a `left` or `right` image the slide enters the `split` group and
the whole body shrinks: the paragraph goes to 23 pt instead of 30.

- the content takes the other half
- the list indents tighten up
- `split.only-header` composes the two contexts

---

![right, filtered](assets/texture.png)

# Filtered

The image goes through the filter the theme declares.

---

[.autoscale: true]

# Autoscale

This slide holds far more text than fits at natural size, so the bisection on
the total height finds the right scale factor.

- a binary search runs on the desired total height
- every iteration redoes the whole layout pass
- the tolerance is one point, the halving factor 0.5
- the font follows, because the assigned height converts into a scale
- blocks cannot grow past their natural height
- with `uniform-column-scaling` every column shares the same factor
- otherwise each column may shrink on its own
- the spacing stays anchored to the typographic metrics
- so the vertical rhythm does not break when the text shrinks
- and the result stays readable even at aggressive scales

---

# Columns

[.column]

## Left

The content splits on the `[.column]` marker.
Columns have weights, not fixed widths.

[.column]

## Right

Each column is laid out separately and then
aligned vertically with the others.
