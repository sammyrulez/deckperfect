#!/bin/sh
# End-to-end check of `deckperfect --mcp`: pipes initialize, initialized,
# tools/list and a render_markdown call into the real executable, then checks
# that stdout holds exactly the three answers, each one line of JSON, and that
# the PNG exists at the requested size.
#
# Usage: Scripts/mcp-smoke.sh            (builds with `swift build` first)
#        DECKPERFECT=path/to/deckperfect Scripts/mcp-smoke.sh
set -eu

cd "$(dirname "$0")/.."
if [ -z "${DECKPERFECT:-}" ]; then
    swift build --product deckperfect >/dev/null
    DECKPERFECT="$(swift build --show-bin-path)/deckperfect"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/deckperfect-mcp-smoke.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/requests.jsonl" <<EOF
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}
{"jsonrpc":"2.0","method":"notifications/initialized"}
{"jsonrpc":"2.0","id":2,"method":"tools/list"}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"render_markdown","arguments":{"markdown":"# Hello from MCP\n\n- one\n- two","pixelWidth":640,"outputDirectory":"$WORK/out"}}}
EOF

"$DECKPERFECT" --mcp < "$WORK/requests.jsonl" > "$WORK/stdout.jsonl" 2> "$WORK/stderr.log"

python3 -I - "$WORK/stdout.jsonl" "$WORK/out/slide.png" <<'PY'
import json, os, subprocess, sys
lines = open(sys.argv[1]).read().splitlines()
assert len(lines) == 3, f"expected 3 answers on stdout, got {len(lines)}: {lines}"
answers = [json.loads(line) for line in lines]
assert [a["id"] for a in answers] == [1, 2, 3], answers
assert answers[0]["result"]["protocolVersion"] == "2025-06-18"
tools = [t["name"] for t in answers[1]["result"]["tools"]]
assert "render_markdown" in tools and len(tools) >= 26, tools
result = answers[2]["result"]
assert result["isError"] is False, result
assert os.path.normpath(result["structuredContent"]["path"]) == os.path.normpath(sys.argv[2]), result
info = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", sys.argv[2]],
                      capture_output=True, text=True, check=True).stdout
assert "pixelWidth: 640" in info and "pixelHeight: 360" in info, info
print(f"ok: {len(tools)} tools, {sys.argv[2]} is 640×360")
PY
