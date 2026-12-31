#!/bin/sh
# smoke.sh — end-to-end check of agent-sidecar against live browser, tadd and museum backends.
#   BIN=./target/agent-sidecar TADD_SESSION=agent scripts/smoke.sh
set -eu

BIN="${BIN:-./target/agent-sidecar}"
URL="${SMOKE_URL:-https://example.com}"
SESSION="${TADD_SESSION:-agent}"
TMP="${TMPDIR:-/tmp}/sidecar-smoke.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }

[ -x "$BIN" ] || fail "no binary at $BIN (build: blood build agent_sidecar.main -o target/agent-sidecar)"

echo "[1] doctor: three backends"
"$BIN" doctor > "$TMP/doctor.txt" || fail "doctor exited non-zero: $(cat "$TMP/doctor.txt")"
grep -q '^browser :9223   -> OK' "$TMP/doctor.txt" || fail "browser backend: $(cat "$TMP/doctor.txt")"
grep -q '^tadd daemon     -> OK' "$TMP/doctor.txt" || fail "tadd backend: $(cat "$TMP/doctor.txt")"
grep -q '^museum archive  -> OK' "$TMP/doctor.txt" || fail "museum backend: $(cat "$TMP/doctor.txt")"

echo "[2] museum CLI search"
"$BIN" museum "multicast" --limit 1 | grep -q 'ipmulticast' || fail "museum CLI search"
"$BIN" museum "SET" --digest rfc-graveyard --limit 1 | grep -q 'rfc-graveyard' || fail "museum CLI digest filter"

echo "[3] MCP: initialize, tools/list (14 tools, derived schema)"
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
  | "$BIN" mcp > "$TMP/mcp.out" 2> "$TMP/mcp.err" || fail "mcp exited non-zero: $(cat "$TMP/mcp.err")"
[ -s "$TMP/mcp.err" ] && fail "mcp wrote to stderr: $(cat "$TMP/mcp.err")"

grep -q '"name":"web_markdown"' "$TMP/mcp.out" || fail "tools/list: web_markdown missing"
grep -q '"name":"tadd_run"' "$TMP/mcp.out" || fail "tools/list: tadd_run missing"
grep -q '"name":"museum_search"' "$TMP/mcp.out" || fail "tools/list: museum_search missing"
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

echo "SMOKE OK (agent-sidecar: browser + tadd + museum over MCP)"
