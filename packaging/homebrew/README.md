# Homebrew

`deckperfect.rb` is the template of the formula published in
[sammyrulez/homebrew-tap](https://github.com/sammyrulez/homebrew-tap). Do not
install it from here: the release workflow fills in the tag, the version and the
checksum, and commits the result to the tap.

The tarball each release publishes holds:

```
deckperfect            universal binary (arm64 + x86_64)
Engines/               MathJax, highlight.js, Mermaid, Observable Plot, with their licences
fetch-open-fonts.sh    installed as deckperfect-fetch-fonts
```

The formula puts the binary and `Engines/` together in `libexec` and links only
the executable into `bin`: the binary resolves the symlink and finds `Engines/`
next to itself.

## Going public — once

1. Make `sammyrulez/deckperfect` public: the release tarballs must be
   downloadable without a token.
2. ~~Add a `LICENSE` to the repository and a `license "<SPDX id>"` line to the
   template.~~ Done: MIT.
3. Create the public repository `sammyrulez/homebrew-tap`, empty is fine.
4. Create a fine-grained token with *Contents: read and write* on
   `homebrew-tap` only, and save it as the `HOMEBREW_TAP_TOKEN` secret of
   `deckperfect`.
5. Bump `version` in `Sources/DeckPerfectCLI/main.swift`, commit, and push a
   tag with the same number (`v0.2.0`): the release fails if they differ.

From then on every tag publishes the release and updates the formula. Until the
secret exists, the `homebrew` job is skipped.
