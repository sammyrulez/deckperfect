import Foundation
import DeckPerfect

/// YAML frontmatter: the YAML subset parser and the presentation settings read from
/// a leading `---` block (Deckset, `customization/01-configuration-commands`).
func runYAMLFrontmatterTests(_ t: TestRunner) {
    let base = URL(fileURLWithPath: "/tmp")
    func deck(_ source: String) -> SlideDeck { DeckParser().parse(source, baseURL: base) }
    func yaml(_ text: String) -> YAMLNode? { try? YAMLSubset.parse(text) }
    func failure(_ text: String) -> YAMLError? {
        do { _ = try YAMLSubset.parse(text); return nil } catch let error as YAMLError { return error } catch { return nil }
    }
    /// The value under `key` in a top-level mapping.
    func value(_ text: String, _ key: String) -> YAMLNode? {
        guard case .mapping(let entries)? = yaml(text) else { return nil }
        return entries.last(where: { $0.key == key })?.value
    }
    func plainText(_ slide: Slide) -> String {
        slide.foreground.map { block -> String in
            switch block {
            case .header(_, _, let inline), .paragraph(let inline): return inline.plainText
            default: return "\(block)"
            }
        }.joined(separator: "\n")
    }

    // MARK: - The YAML subset

    t.section("YAML subset")

    t.test("a block mapping keeps its keys in order") {
        guard case .mapping(let entries)? = yaml("title: Quarterly results\ntheme: Zodiak, 1\n") else {
            return t.fail("not a mapping")
        }
        t.equal(entries.map(\.key), ["title", "theme"])
        t.equal(entries[1].value, .scalar("Zodiak, 1"))
    }

    t.test("plain scalars stop at a comment, and `#` without a space before is text") {
        t.equal(value("color: '#F7F4ED' # warm paper", "color"), .scalar("#F7F4ED"))
        t.equal(value("a: issue#3", "a"), .scalar("issue#3"))
        t.equal(value("a: text # comment", "a"), .scalar("text"))
        t.equal(value("a: # only a comment", "a"), .null)
    }

    t.test("single-quoted scalars escape a quote by doubling it") {
        t.equal(value("a: 'it''s # here'", "a"), .scalar("it's # here"))
    }

    t.test("double-quoted scalars read the usual escapes") {
        t.equal(value(#"a: "tab\there \"q\" \u00e8 \\ end""#, "a"), .scalar("tab\there \"q\" è \\ end"))
        t.equal(value(#"a: "line\nbreak""#, "a"), .scalar("line\nbreak"))
    }

    t.test("null values: empty, `~`, `null`") {
        t.equal(value("a:\nb: ~\nc: null\nd: 'null'", "a"), .null)
        t.equal(value("a:\nb: ~\nc: null", "b"), .null)
        t.equal(value("a:\nb: ~\nc: null", "c"), .null)
        t.equal(value("d: 'null'", "d"), .scalar("null"))
    }

    t.test("booleans and numbers stay as written") {
        t.equal(value("a: true", "a"), .scalar("true"))
        t.equal(value("a: no", "a"), .scalar("no"))
        t.equal(value("a: 20", "a"), .scalar("20"))
    }

    t.test("flow sequences and mappings") {
        t.equal(value("tags: [work, 'quarterly', \"q, 4\"]", "tags"),
                .sequence([.scalar("work"), .scalar("quarterly"), .scalar("q, 4")]))
        t.equal(value("m: {a: 1, b: [x]}", "m"),
                .mapping([YAMLEntry(key: "a", value: .scalar("1")),
                          YAMLEntry(key: "b", value: .sequence([.scalar("x")]))]))
        t.equal(value("tags: []", "tags"), .sequence([]))
    }

    t.test("a flow sequence may span lines") {
        t.equal(value("tags: [a,\n  b]\nnext: 1", "tags"), .sequence([.scalar("a"), .scalar("b")]))
    }

    t.test("block sequences, indented or at the key's level") {
        t.equal(value("tags:\n  - a\n  - b\nx: 1", "tags"), .sequence([.scalar("a"), .scalar("b")]))
        t.equal(value("aliases:\n- one\n- two\nx: 1", "aliases"), .sequence([.scalar("one"), .scalar("two")]))
        t.equal(value("aliases:\n- one\n- two\nx: 1", "x"), .scalar("1"))
    }

    t.test("compact mappings inside a sequence") {
        t.equal(value("people:\n  - name: Ada\n    role: author\n  - name: Bob", "people"),
                .sequence([.mapping([YAMLEntry(key: "name", value: .scalar("Ada")),
                                     YAMLEntry(key: "role", value: .scalar("author"))]),
                           .mapping([YAMLEntry(key: "name", value: .scalar("Bob"))])]))
    }

    t.test("nested mappings") {
        t.equal(value("custom:\n  owner: me\n  deep:\n    x: 1\nafter: yes", "custom"),
                .mapping([YAMLEntry(key: "owner", value: .scalar("me")),
                          YAMLEntry(key: "deep", value: .mapping([YAMLEntry(key: "x", value: .scalar("1"))]))]))
        t.equal(value("custom:\n  owner: me\nafter: yes", "after"), .scalar("yes"))
    }

    t.test("a literal block keeps its lines, comments included") {
        let text = "pause-screen: |\n  # Back in 10 minutes\n\n  Please leave your questions.\nnext: 1"
        t.equal(value(text, "pause-screen"), .scalar("# Back in 10 minutes\n\nPlease leave your questions.\n"))
        t.equal(value(text, "next"), .scalar("1"))
    }

    t.test("chomping indicators") {
        t.equal(value("a: |-\n  x\n  y\n\n", "a"), .scalar("x\ny"))
        t.equal(value("a: |+\n  x\n\n", "a"), .scalar("x\n\n"))
        t.equal(value("a: |\n  x\n\n\n", "a"), .scalar("x\n"))
    }

    t.test("an explicit indentation indicator keeps leading spaces") {
        t.equal(value("a: |2\n    indented\n  flush", "a"), .scalar("  indented\nflush\n"))
    }

    t.test("a folded block joins lines with spaces and keeps blank lines") {
        t.equal(value("a: >\n  one\n  two\n\n  three\n", "a"), .scalar("one two\nthree\n"))
        t.equal(value("a: >-\n  one\n    more\n  two", "a"), .scalar("one\n  more\ntwo"))
    }

    t.test("a plain scalar may continue on more-indented lines") {
        t.equal(value("a: one\n  two\nb: 1", "a"), .scalar("one two"))
    }

    t.test("quoted scalars may span lines") {
        t.equal(value("a: 'one\n  two'\nb: 1", "a"), .scalar("one two"))
    }

    t.test("quoted keys") {
        t.equal(value("'my key': v", "my key"), .scalar("v"))
    }

    t.test("anchors and tags are skipped") {
        t.equal(value("a: !!str 12", "a"), .scalar("12"))
        t.equal(value("a: &x hello", "a"), .scalar("hello"))
    }

    t.test("a top-level scalar, sequence or nothing is not a mapping") {
        t.equal(yaml("# Title\n"), .null)
        t.equal(yaml(""), .null)
        t.equal(yaml("Just a sentence."), .scalar("Just a sentence."))
        t.equal(yaml("- a\n- b"), .sequence([.scalar("a"), .scalar("b")]))
    }

    t.test("malformed YAML is an error with a line") {
        t.equal(failure("a: b: c")?.line, 1)
        t.equal(failure("a: 1\nb: 'open")?.line, 2)
        t.isTrue(failure("a: 1\n\tb: 2") != nil, "tab indentation")
        t.isTrue(failure("a: 1\n   b: 2") != nil, "unexpected indentation")
        t.isTrue(failure("a: 1\nplain text") != nil, "text after a mapping")
        t.isTrue(failure("a: [1, 2") != nil, "unclosed flow")
        t.isTrue(failure("a: *alias") != nil, "aliases")
        t.isTrue(failure("a: \"x\" trailing") != nil, "text after a quote")
    }

    // MARK: - Frontmatter in the deck

    t.section("YAML frontmatter")

    let docsExample = """
    ---
    title: Quarterly results
    theme: Zodiak, 1
    autoscale: true
    slidenumbers: true
    tags: [work, quarterly]
    footer: '**Draft**'
    pause-screen: |
      # Back in 10 minutes

      Please leave your questions in the chat.
    ---

    # Quarterly results
    """

    t.test("the documentation's example") {
        let d = deck(docsExample)
        t.equal(d.options.title, "Quarterly results")
        t.equal(d.options.themeName, "Zodiak")
        t.equal(d.options.themeVariant, 1)
        t.equal(d.slides.count, 1)
        t.equal(d.slides[0].options.autoscale, true)
        t.equal(d.slides[0].options.displaySlideNumber, true)
        t.equal(d.slides[0].options.footerText, "**Draft**")
        t.equal(plainText(d.slides[0]), "Quarterly results")
        t.equal(d.warnings, [])
    }

    t.test("Obsidian properties stay out of the slides, silently") {
        let d = deck("---\naliases:\n  - QR\ntags:\n- work\ncreated: 2026-12-01\ncustom:\n  owner: me\nslidenumbers: yes\n---\n# One")
        t.equal(d.slides.count, 1)
        t.equal(plainText(d.slides[0]), "One")
        t.equal(d.slides[0].options.displaySlideNumber, true)
        t.equal(d.warnings, [])
    }

    t.test("a list or mapping under a setting is not a value") {
        let d = deck("---\ntheme: [Zodiak, 1]\nfooter:\n  text: x\n---\n# One")
        t.equal(d.options.themeName, nil)
        t.equal(d.slides[0].options.footerText, nil)
        t.equal(d.warnings.count, 2)
        t.equal(d.slides.count, 1)
    }

    t.test("quoting and comments") {
        let d = deck("---\nbackground-color: '#F7F4ED' # paper\nfooter: \"a: b\"\ntitle: Plain # comment\n---\n# One")
        t.equal(d.slides[0].options.backgroundColor, ColorValue("#F7F4ED"))
        t.equal(d.slides[0].options.footerText, "a: b")
        t.equal(d.options.title, "Plain")
    }

    t.test("an unquoted hex colour is a comment, so the setting is empty") {
        let d = deck("---\nbackground-color: #F7F4ED\n---\n# One")
        t.equal(d.slides[0].options.backgroundColor, nil)
    }

    t.test("a literal block footer keeps its lines") {
        let d = deck("---\nfooter: |\n  **Draft**\n  Second line\n---\n# One")
        t.equal(d.slides[0].options.footerText, "**Draft**\nSecond line")
    }

    t.test("keys are case-insensitive, like the plain commands") {
        t.equal(deck("---\nTitle: X\n---\n# One").options.title, "X")
    }

    t.test("YAML null is the empty value, which is true for booleans") {
        t.equal(deck("---\nslidenumbers:\n---\n# One").slides[0].options.displaySlideNumber, true)
        t.equal(deck("---\nautoscale: false\n---\n# One").slides[0].options.autoscale, false)
    }

    t.test("a plain command after the frontmatter wins") {
        let d = deck("---\nfooter: yaml\ntheme: Zodiak\n---\nfooter: plain\n\n# One")
        t.equal(d.slides[0].options.footerText, "plain")
        t.equal(d.options.themeName, "Zodiak")
        t.equal(plainText(d.slides[0]), "One")
    }

    t.test("a plain command before the frontmatter wins too") {
        let d = deck("footer: plain\n\n---\nfooter: yaml\nautoscale: true\n---\n\n# One")
        t.equal(d.slides[0].options.footerText, "plain")
        t.equal(d.slides[0].options.autoscale, true)
        t.equal(d.slides.count, 1)
    }

    t.test("a per-slide command beats the frontmatter") {
        let d = deck("---\nautoscale: true\n---\n# One\n\n---\n\n[.autoscale: false]\n# Two")
        t.equal(d.slides[0].options.autoscale, true)
        t.equal(d.slides[1].options.autoscale, false)
    }

    t.test("later `---` lines are separators, and a second YAML-looking block is a slide") {
        let d = deck("---\ntitle: T\n---\n# One\n\n---\n\n# Two\n\n---\nfooter: x\n---\n")
        t.equal(d.slides.count, 3)
        t.equal(d.slides[0].options.footerText, nil)
    }

    t.test("settings without effect behave as their plain spelling") {
        let d = deck("---\ntime-budget: 20\npause-screen: |\n  # Pause\n---\n# One")
        t.equal(d.warnings, [])
        t.equal(d.slides.count, 1)
    }

    // MARK: - Backward compatibility

    t.section("YAML frontmatter — backward compatibility")

    t.test("a deck without frontmatter is unchanged") {
        let d = deck("theme: Dark, 2\nfooter: foot\n\n# One\n\n---\n\n# Two")
        t.equal(d.options.themeName, "Dark")
        t.equal(d.slides.count, 2)
        t.equal(d.slides[0].options.footerText, "foot")
    }

    t.test("a leading separator before a heading is still a separator") {
        let d = deck("---\n# One\n---\n# Two")
        t.equal(d.slides.count, 2)
        t.equal(plainText(d.slides[0]), "One")
        t.equal(d.warnings, [])
    }

    t.test("a leading separator before prose or a list is still a separator") {
        let prose = deck("---\nSome text: with a colon in it, then more.\n\nAnd a paragraph.\n---\n# Two")
        t.equal(prose.slides.count, 2)
        let list = deck("---\n- a\n- b\n---\n# Two")
        t.equal(list.slides.count, 2)
        t.equal(list.warnings, [])
    }

    t.test("a malformed block stays as slide content, with a warning") {
        let d = deck("---\ntitle: a: b\nfooter: x\n---\n# Two")
        t.equal(d.slides.count, 2)
        t.isTrue(plainText(d.slides[0]).contains("title: a: b"), "the block is on the first slide")
        t.equal(d.options.title, nil)
        t.equal(d.warnings.count, 1)
        t.isTrue(d.warnings.first?.contains("line 2") ?? false, "the warning names the document line")
    }

    t.test("without a closing `---` there is no frontmatter") {
        let d = deck("---\ntitle: T\n\n# One")
        t.equal(d.options.title, nil)
        t.equal(d.slides.count, 1)
    }

    t.test("a separator after plain commands still separates when the block is a slide") {
        let d = deck("theme: Dark\n\n---\n\n# One\n\n---\n\n# Two")
        t.equal(d.options.themeName, "Dark")
        t.equal(d.slides.count, 2)
    }
}
