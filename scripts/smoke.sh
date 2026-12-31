#!/bin/sh
# smoke.sh — end-to-end check of agent-sidecar against live browser (page API + CDP), tadd and museum backends.
#   BIN=./target/agent-sidecar TADD_SESSION=agent scripts/smoke.sh
set -eu

BIN="${BIN:-./target/agent-sidecar}"
URL="${SMOKE_URL:-https://example.com}"
SESSION="${TADD_SESSION:-agent}"
TMP="${TMPDIR:-/tmp}/sidecar-smoke.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

PAGE='data:text/html,%3Cinput%20id%3Dq%3E%3Cbutton%20id%3Db%20onclick%3D%22document.getElementById%28%27t%27%29.textContent%3Ddocument.getElementById%28%27q%27%29.value%22%3Ego%3C%2Fbutton%3E%3Cp%20id%3Dt%3Einit%3C%2Fp%3E'

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }

[ -x "$BIN" ] || fail "no binary at $BIN (build: blood build agent_sidecar.main -o target/agent-sidecar)"

echo "[1] doctor: four backends (page API, CDP, tadd, museum)"
"$BIN" doctor > "$TMP/doctor.txt" || fail "doctor exited non-zero: $(cat "$TMP/doctor.txt")"
grep -q '^browser :9223   -> OK' "$TMP/doctor.txt" || fail "browser page API: $(cat "$TMP/doctor.txt")"
grep -q '^CDP :9222        -> OK .*blood-browser' "$TMP/doctor.txt" || fail "CDP endpoint: $(cat "$TMP/doctor.txt")"
grep -q '^tadd daemon     -> OK' "$TMP/doctor.txt" || fail "tadd backend: $(cat "$TMP/doctor.txt")"
grep -q '^museum archive  -> OK' "$TMP/doctor.txt" || fail "museum backend: $(cat "$TMP/doctor.txt")"

echo "[2] museum CLI search"
"$BIN" museum "multicast" --limit 1 | grep -q 'ipmulticast' || fail "museum CLI search"
"$BIN" museum "SET" --digest rfc-graveyard --limit 1 | grep -q 'rfc-graveyard' || fail "museum CLI digest filter"

echo "[3] MCP: initialize, tools/list (27 tools, derived schemas), page API + tadd + museum tools"
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"web_markdown\",\"arguments\":{\"url\":\"$URL\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"web_links\",\"arguments\":{\"url\":\"$URL\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"web_extract\",\"arguments\":{\"url\":\"$URL\",\"spec\":{\"about\":\"p\"}}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"tools/call\",\"params\":{\"name\":\"web_eval\",\"arguments\":{\"url\":\"$URL\",\"script\":\"document.title\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/call\",\"params\":{\"name\":\"tadd_run\",\"arguments\":{\"cmd\":\"echo sidecar-smoke-ok\",\"session\":\"$SESSION\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"tools/call\",\"params\":{\"name\":\"tadd_blocks\",\"arguments\":{\"session\":\"$SESSION\",\"limit\":3}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"tools/call\",\"params\":{\"name\":\"tadd_snap\",\"arguments\":{\"session\":\"$SESSION\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"tools/call\",\"params\":{\"name\":\"tadd_search\",\"arguments\":{\"session\":\"$SESSION\",\"query\":\"sidecar-smoke-ok\",\"limit\":2}}}" \
  '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"tadd_sessions","arguments":{}}}' \
  '{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"museum_search","arguments":{"query":"multicast","limit":2}}}' \
  '{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"museum_entry","arguments":{"id":"tron"}}}' \
  '{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"museum_digests","arguments":{}}}' \
  '{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"web_markdown","arguments":{"bad":1}}}' \
  "{\"jsonrpc\":\"2.0\",\"id\":16,\"method\":\"tools/call\",\"params\":{\"name\":\"web_html\",\"arguments\":{\"url\":\"$URL\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":17,\"method\":\"tools/call\",\"params\":{\"name\":\"web_metadata\",\"arguments\":{\"url\":\"$URL\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":18,\"method\":\"tools/call\",\"params\":{\"name\":\"web_tables\",\"arguments\":{\"url\":\"$URL\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":19,\"method\":\"tools/call\",\"params\":{\"name\":\"web_screenshot\",\"arguments\":{\"url\":\"$URL\",\"path\":\"$TMP/page.png\"}}}" \
  "{\"jsonrpc\":\"2.0\",\"id\":20,\"method\":\"tools/call\",\"params\":{\"name\":\"web_pdf\",\"arguments\":{\"url\":\"$URL\",\"path\":\"$TMP/page.pdf\"}}}" \
  | "$BIN" mcp > "$TMP/mcp.out" 2> "$TMP/mcp.err" || fail "mcp exited non-zero: $(cat "$TMP/mcp.err")"
[ -s "$TMP/mcp.err" ] && fail "mcp wrote to stderr: $(cat "$TMP/mcp.err")"

grep -q '"name":"web_markdown"' "$TMP/mcp.out" || fail "tools/list: web_markdown missing"
grep -q '"name":"tadd_run"' "$TMP/mcp.out" || fail "tools/list: tadd_run missing"
grep -q '"name":"museum_search"' "$TMP/mcp.out" || fail "tools/list: museum_search missing"
grep -q '"name":"browser_open"' "$TMP/mcp.out" || fail "tools/list: browser_open missing"
grep -q '"name":"browser_screenshot"' "$TMP/mcp.out" || fail "tools/list: browser_screenshot missing"
grep -q '"name":"web_pdf"' "$TMP/mcp.out" || fail "tools/list: web_pdf missing"
[ "$(grep -o '"name":"[a-z_]*","description"' "$TMP/mcp.out" | wc -l)" -eq 27 ] || fail "tools/list: expected 27 tools, got $(grep -o '"name":"[a-z_]*","description"' "$TMP/mcp.out" | wc -l)"
grep -q '"spec":{"type":"object"' "$TMP/mcp.out" || fail "tools/list: derived schema for web_extract.spec is not object"
grep -q '"required":\["url"\]' "$TMP/mcp.out" || fail "tools/list: derived required list missing"
grep -q 'documentation examples' "$TMP/mcp.out" || fail "web_markdown returned no content"
grep -q 'iana.org/help/example-domains' "$TMP/mcp.out" || fail "web_links returned no links"
grep -q 'about' "$TMP/mcp.out" || fail "web_extract returned no data"
grep -q 'Example Domain' "$TMP/mcp.out" || fail "web_eval returned no title"
grep -q 'sidecar-smoke-ok' "$TMP/mcp.out" || fail "tadd_run returned no output"
grep -q '\[exit 0\]' "$TMP/mcp.out" || fail "tadd_run returned no exit code"
grep -q 'p0-b' "$TMP/mcp.out" || fail "tadd_blocks returned no blocks"
grep -q 'ipmulticast' "$TMP/mcp.out" || fail "museum_search returned no hits"
grep -q 'TRON / BTRON' "$TMP/mcp.out" || fail "museum_entry returned no entry"
grep -q 'rfc-graveyard' "$TMP/mcp.out" || fail "museum_digests returned no digests"
grep -q 'bad arguments' "$TMP/mcp.out" || fail "bad arguments were not reported"
grep -q 'DOCTYPE html' "$TMP/mcp.out" || fail "web_html returned no markup"
grep -q 'open_graph' "$TMP/mcp.out" || fail "web_metadata returned no metadata"
grep -q 'saved .*page.png .* bytes PNG' "$TMP/mcp.out" || fail "web_screenshot did not save a PNG"
grep -q 'saved .*page.pdf .* bytes PDF' "$TMP/mcp.out" || fail "web_pdf did not save a PDF"
file "$TMP/page.png" | grep -q 'PNG image data' || fail "web_screenshot file is not a PNG"
head -c 4 "$TMP/page.pdf" | grep -q '%PDF' || fail "web_pdf file is not a PDF"

echo "[4] MCP: live browser over CDP (open, fill, click, eval, wait, screenshot, tabs)"
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  "{\"jsonrpc\":\"2.0\",\"id\":21,\"method\":\"tools/call\",\"params\":{\"name\":\"browser_open\",\"arguments\":{\"url\":\"$PAGE\"}}}" \
  '{"jsonrpc":"2.0","id":22,"method":"tools/call","params":{"name":"browser_fill","arguments":{"selector":"#q","value":"mint tea"}}}' \
  '{"jsonrpc":"2.0","id":23,"method":"tools/call","params":{"name":"browser_click","arguments":{"selector":"#b"}}}' \
  '{"jsonrpc":"2.0","id":24,"method":"tools/call","params":{"name":"browser_eval","arguments":{"script":"document.getElementById(\"t\").textContent"}}}' \
  '{"jsonrpc":"2.0","id":25,"method":"tools/call","params":{"name":"browser_wait","arguments":{"selector":"#t","timeout_ms":5000}}}' \
  "{\"jsonrpc\":\"2.0\",\"id\":26,\"method\":\"tools/call\",\"params\":{\"name\":\"browser_screenshot\",\"arguments\":{\"path\":\"$TMP/tab.png\"}}}" \
  '{"jsonrpc":"2.0","id":27,"method":"tools/call","params":{"name":"browser_tabs","arguments":{}}}' \
  '{"jsonrpc":"2.0","id":28,"method":"tools/call","params":{"name":"browser_click","arguments":{"selector":"#missing"}}}' \
  | "$BIN" mcp > "$TMP/cdp.out" 2> "$TMP/cdp.err" || fail "mcp (cdp) exited non-zero: $(cat "$TMP/cdp.err")"
[ -s "$TMP/cdp.err" ] && fail "mcp (cdp) wrote to stderr: $(cat "$TMP/cdp.err")"

grep -q 'tab ' "$TMP/cdp.out" || fail "browser_open returned no tab id"
grep -q 'url data:text/html' "$TMP/cdp.out" || fail "browser_open did not navigate to the data URL"
grep -q 'filled 8 chars' "$TMP/cdp.out" || fail "browser_fill did not fill the input"
grep -q 'clicked <button>' "$TMP/cdp.out" || fail "browser_click did not click the button"
grep -q '"text":"mint tea"' "$TMP/cdp.out" || fail "browser_eval did not read the updated DOM"
grep -q 'selector #t matched' "$TMP/cdp.out" || fail "browser_wait did not match the selector"
grep -q 'saved .*tab.png .* bytes PNG' "$TMP/cdp.out" || fail "browser_screenshot did not save a PNG"
file "$TMP/tab.png" | grep -q 'PNG image data' || fail "browser_screenshot file is not a PNG"
grep -q 'no element matches selector #missing' "$TMP/cdp.out" || fail "browser_click did not report a missing selector"

TAB_ID=$(sed -n 's/.*"text":"tab \([0-9A-Fa-f]*\)\\n.*/\1/p' "$TMP/cdp.out" | head -1)
[ -n "$TAB_ID" ] || fail "could not extract the tab id from browser_open"
echo "[5] MCP: browser_close ${TAB_ID}"
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  "{\"jsonrpc\":\"2.0\",\"id\":29,\"method\":\"tools/call\",\"params\":{\"name\":\"browser_close\",\"arguments\":{\"tab\":\"$TAB_ID\"}}}" \
  | "$BIN" mcp > "$TMP/close.out" 2> "$TMP/close.err" || fail "mcp (close) exited non-zero: $(cat "$TMP/close.err")"
grep -q "closed tab ${TAB_ID}" "$TMP/close.out" || fail "browser_close did not close ${TAB_ID}"

echo "SMOKE OK (agent-sidecar: page API + CDP + tadd + museum over MCP, 27 tools)"
