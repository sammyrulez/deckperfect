# Template for the formula published in sammyrulez/homebrew-tap.
# The release workflow fills in @TAG@, @VERSION@ and @SHA256@.
class Deckperfect < Formula
  desc "Renders Markdown presentations as PDF and presents them on screen"
  homepage "https://github.com/sammyrulez/deckperfect"
  license "MIT"
  url "https://github.com/sammyrulez/deckperfect/releases/download/@TAG@/deckperfect-@TAG@-macos-universal.tar.gz"
  version "@VERSION@"
  sha256 "@SHA256@"

  depends_on macos: :ventura

  def install
    # The binary looks for Engines/ next to itself, after resolving symlinks:
    # both live in libexec and only the executable is linked into bin.
    libexec.install "deckperfect", "Engines"
    bin.install_symlink libexec/"deckperfect"
    bin.install "fetch-open-fonts.sh" => "deckperfect-fetch-fonts"
  end

  def caveats
    <<~EOS
      The themes look best with their free fonts installed:
        deckperfect-fetch-fonts --install
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/deckperfect --version")
    (testpath/"deck.md").write "# Hello\n\n---\n\n$$e^{i\\pi} + 1 = 0$$\n"
    system bin/"deckperfect", "--strict", testpath/"deck.md", "-o", testpath/"deck.pdf"
    assert_path_exists testpath/"deck.pdf"
    initialize = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}'
    assert_match '"protocolVersion":"2025-06-18"', pipe_output("#{bin}/deckperfect --mcp", initialize)
  end
end
