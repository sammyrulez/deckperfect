# Plan: Observable Plot charts

Spec: `docs/superpowers/specs/2026-12-18-plot-charts-design.md`.
Tests in `Sources/DeckPerfectTests/PlotChartsTests.swift`.

1. `fetch-engines.sh` builds `observable-plot.js` from D3 + Plot (npm, ISC).
2. `PlotDataLoader`: CSV/JSON shapes, inference, `dataTypes` with errors naming
   column and row, dates as `{"$date": ms}`.
3. `PlotSpec`: top-level and per-mark `data`/`dataFile`, mark whitelist,
   transform validation, x-order rule, `datasetReferences`, request JSON.
4. Plot in WebKit: `WebVectorizer.plot(request:)` with the driver that builds
   marks, transforms, theme CSS, figure measurement; `PlotEngine` on top of it,
   cache keyed on the resolved request; `PlotTheme` (fonts, palette).
5. `PlotDiagnostic`: native diagnostic figure; `NodeBuilder` uses it.
6. `DatasetMonitor` + `DatasetWatcher`; rasterizer invalidation; wiring in
   `--present`.
7. `TextBundleWriter`, `--textbundle`, `.textbundle` input.
8. Example deck, render, look at it. README, AUTHORING.
