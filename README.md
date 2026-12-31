<p align="center"><img src="docs/icon.svg" width="88" height="88" alt="agent-sidecar icon"></p>

<p align="center"><img src="docs/banner.svg" alt="agent-sidecar" width="100%"></p>

<p align="center"><img src="docs/badge-blood.svg" alt="Blood 0.0.28"> <img src="docs/badge-version.svg" alt="version 0.2.0"> <img src="docs/badge-license.svg" alt="MIT"> <img src="docs/badge-deps.svg" alt="std + pkg"> <img src="docs/badge-tests.svg" alt="tests green"></p>

# agent-sidecar

**One Blood binary, three backends for an AI agent — browser (page API + live CDP tabs), terminal, museum — over MCP stdio, with tool schemas derived from Blood types.**

`agent-sidecar` is a 2.4 MB native executable (Blood 0.0.28, zero Python, zero Node) that exposes three local services to any MCP client as 27 tools:

| Backend | Transport | Tools |
| --- | --- | --- |
| **Browser page API** — [blood-browser](https://github.com/context-dot-dev/blood-browser) | HTTP `127.0.0.1:9223` | `web_markdown`, `web_text`, `web_html`, `web_links`, `web_extract`, `web_eval`, `web_metadata`, `web_tables`, `web_screenshot`, `web_pdf` |
| **Browser live tabs** — blood-browser DevTools (CDP) | HTTP `/json/*` + WebSocket `127.0.0.1:9222` | `browser_tabs`, `browser_open`, `browser_eval`, `browser_click`, `browser_fill`, `browser_wait`, `browser_screenshot`, `browser_close` |
| **Terminal** — [tadd](https://github.com/kostyk348/tadd) daemon | Unix socket JSON-RPC | `tadd_run`, `tadd_blocks`, `tadd_block`, `tadd_snap`, `tadd_search`, `tadd_sessions` |
| **Museum** — Lost Tech Museum archive (`api/entries.json`) | read-only FS | `museum_search`, `museum_entry`, `museum_digests` |

The page API is stateless (fetch → Markdown/HTML/links/JSON/screenshot/PDF). The CDP tools drive **live tabs**: `browser_open` creates a tab, sets the viewport, navigates and waits for load; `browser_fill`/`browser_click`/`browser_eval`/`browser_wait` act on that tab; `browser_screenshot` captures it as PNG. Tabs live in the browser server, so they survive across MCP calls; `tab` picks a tab by id or prefix (default: the most recent).

## Demo

<p align="center"><img src="docs/demo.svg" alt="agent-sidecar terminal demo" width="100%"></p>

<p align="center"><img src="docs/flow.svg" alt="agent-sidecar pipeline" width="100%"></p>

## Rethinking MCP on Blood

Two things the usual tool stack does by hand are done by the compiler here.

### 1. Tool schema = Blood type (`@derive(ToolSchema)`)

MCP wants a hand-written JSON Schema string next to the typed arguments; they drift apart. Here the arguments **are** the schema: mark the struct `@derive(std.Json, agent_sidecar.ToolSchema)` and a user-written Blood deriver (`@deriver(derive_tool_schema)`) builds the JSON Schema at compile time from the struct's fields — names, JSON types (`str` / `bool` / integers / floats / `Option<T>` / `Vec<T>`), `required` (everything that is not `Option<..>`) and per-field `///` doc comments as `description`:

```blood
@derive(std.Json, agent_sidecar.ToolSchema)
pub struct ExtractArgs {
    /// Page URL (http or https)
    pub url: str,
    /// Map of field name to CSS selector (JSON object)
    @ToolSchema(json_type: "object")
    @std.Json(raw: true)
    pub spec: str,
    /// CSS selector to wait for after load
    pub wait_for: Option<str>,
}
```

becomes, at compile time:

```json
{"type":"object","properties":{
  "url":{"type":"string","description":"Page URL (http or https)"},
  "spec":{"type":"object","description":"Map of field name to CSS selector (JSON object)"},
  "wait_for":{"type":"string","description":"CSS selector to wait for after load"}},
 "required":["url","spec"]}
```

`mcp.Schema.parse(ExtractArgs.input_schema())` then feeds `pkg/mcp` — no schema string in the source, no drift between docs and decoder. A field attribute `@ToolSchema(json_type: "object")` overrides the inferred type for raw-JSON fields (`@std.Json(raw: true)`).

### 2. JSON is a codec, not a string

- Requests are structs: `std.json.encode(PageRequest { .. })` → `.with_json_body(..)`; `@std.Json(omit_empty: true)` per field drops unset `Option`s.
- tadd RPC parameters are structs (`SessionParams`, `InputParams`, …) encoded by `std.json.encode`; `Vec<u8>` becomes a JSON byte array automatically.
- Responses are typed: `std.json.decode<BlocksResult>(data)` into `@derive(std.Json)` structs with declared defaults (`pane: u64 = 0`) — no cursor walks, no manual JSON parsing. Only the two envelopes that are genuinely unions (blood-browser's `content`/`data`/`error` and tadd's `ok`/`error`) are read with `std.json.Cursor`.
- One typed error (`Fail { message }`) across all three backends.

## Build

```sh
blood check .
blood test
blood build agent_sidecar.main -o target/agent-sidecar
```

Dependencies are first-party packages fetched at Blood 0.0.28: `http`, `mcp`, `mcp.stdio`, `tls`.

## Usage

```sh
agent-sidecar mcp                                      # MCP server on stdio (14 tools)
agent-sidecar doctor                                   # check the three backends
agent-sidecar museum QUERY [--digest D] [--limit N]    # search the museum archive
agent-sidecar help | --version
```

Environment: `SIDECAR_BROWSER` (default `http://127.0.0.1:9223`), `SIDECAR_TADD_SOCK` (default `$TADD_SOCK`, else the first connectable of `$XDG_RUNTIME_DIR/tadd/tadd.sock`, `~/.local/share/tadd/tadd.sock`, `/tmp/tadd-<uid>/tadd.sock`), `SIDECAR_MUSEUM` (default the local `lost-tech-museum/api/entries.json`).

### Real output

```sh
$ agent-sidecar doctor
browser :9223   -> OK {"ok":true}
tadd daemon     -> OK pong
museum archive  -> OK 83 entries

$ agent-sidecar museum "архитектур" --limit 2
tron — TRON / BTRON [lost-ideas-1980s-2000s] (score 4, match: what)
  Открытая архитектура ОС реального времени: ITRON (встраиваемые), BTRON (персональные системы), MTRON/STRON — плюс свободная лиценз…
  https://kostyk348.github.io/lost-tech-museum/digests/lost-ideas-1980s-2000s/#c-tron
genmagic — General Magic: Magic Cap + Telescript [lost-ideas-1980s-2000s] (score 2, match: pitch)
  …durable execution («место» агента с журналом и восстановлением). Это архитектура того, что MCP/A2A сейчас пытаются собрать на уровне…
```

MCP probe (initialize → tools/list → tools/call), real responses:

```sh
$ agent-sidecar mcp
tools(27): web_markdown,web_text,web_links,web_extract,web_eval,tadd_run,tadd_blocks,tadd_block,tadd_snap,tadd_search,tadd_sessions,museum_search,museum_entry,museum_digests,web_html,web_metadata,web_tables,web_screenshot,web_pdf,browser_tabs,browser_open,browser_eval,browser_click,browser_fill,browser_wait,browser_screenshot,browser_close
schema(web_extract.spec): {"type":"object","description":"Map of field name to CSS selector (JSON object)"}
tadd_run: sidecar-tadd-ok | Linux | [exit 0]
web_extract: {"about":"This domain is for use in documentation examples without needing permission. ..."}
web_eval: "Example Domain"
tadd_blocks: p0-b6	0	-	-	 | p0-b5	0	0	0ms	echo sidecar-tadd-ok
museum_search: ipmulticast — IP multicast и MBone — групповая доставка [rfc-graveyard] (score 7...
# live tab (CDP):
browser_open data:text/html,<input id=q><button id=b>go</button><p id=t>init</p> -> tab 1C41EBD9... / url data:text/html,... / title
browser_fill #q "mint tea" -> filled 8 chars
browser_click #b -> clicked <button>
browser_eval document.getElementById("t").textContent -> mint tea
browser_screenshot tab.png -> saved tab.png (3120 bytes PNG)
```

Register it with an MCP client:

```sh
hermes mcp add agent-sidecar --command "$(command -v agent-sidecar)" --args mcp
claude mcp add agent-sidecar -- "$(command -v agent-sidecar)" mcp
```

## How it works

```
agent-sidecar (one process, stdio MCP)
  ├─ browser.blood  PageRequest/ExtractRequest → std.json.encode → POST /v1/* (pkg/http, loopback);
  │                 binary endpoints (screenshot, pdf) → raw bytes → PNG/PDF file
  ├─ cdp.blood      /json/list|new|close over HTTP + Runtime.evaluate/Page.navigate/
  │                 Page.captureScreenshot/Emulation.* over WebSocket (pkg/http WsConn, RFC 6455);
  │                 screenshots: base64 → std.enc.base64_decode_vec → PNG file
  ├─ tadd.blood     typed params → JSON-RPC over Unix socket (std.os.unix_connect/recv/send_all)
  ├─ museum.blood   api/entries.json → @derive(std.Json) MuseumFile → substring search in Blood
  ├─ schema.blood   @derive(ToolSchema) deriver: struct fields → JSON Schema string literal
  ├─ tools.blood    27 argument structs + handlers (typed decode, typed results)
  ├─ mcp_server.blood  mcp.Catalog/Session/stdio.Runner loop
  └─ main.blood     mcp | doctor | museum | help
```

`tadd_run` finds the pane's waiting prompt block (`running == true`, empty `cmd`), sends the command line, polls `block.get` every 20 ms until the block closes, returns its output and `[exit N]`. `museum_search` scores a hit per matching field (`name` 3, `what`/`why`/`pitch` 2, `death`/`now`/`years`/`id` 1) and shows a snippet around the first match.

## Limits and boundaries

- Needs `blood-browser serve --port 9223` (page API tools), `blood-browser serve --cdp --port 9222` (live tab tools) and a running `tadd` daemon whose pane shell emits OSC 133 markers (tadd tools); `doctor` says which one is missing.
- `browser_click`/`browser_fill` act through the DOM (`el.click()`, `value` + `input`/`change` events), not synthetic OS-level mouse/keyboard input; canvas-only hit areas and native pickers are out of scope.
- Live tabs are not persisted by the sidecar: if the CDP server restarts, `browser_tabs` is empty and a new `browser_open` is needed.
- Museum search reads a single local JSON file (`api/entries.json`); it does not fetch the site and does not write anything.
- Browser access is plain `http://` loopback to blood-browser only (`allow_http: true, allow_private_ips: true` for this hop); `pkg/tls` is linked only because `http.Client.Live` needs a `tls.Tls` layer and is never used for a TLS request.
- `tadd_run` requires a shell with OSC 133 integration; without it `tadd_run`/`tadd_blocks` fail with an explanatory message (use `tadd_snap`).
- Schemas are derived from `str`/`bool`/numbers/`Option`/`Vec`; nested structs become `{"type":"object"}` (no deep schema), enums are not generated.
- Blood is pre-alpha: built and tested against Blood 0.0.28; 24 unit tests + `scripts/smoke.sh` (doctor, museum CLI, 27 tools over MCP, live CDP flow fill → click → eval → wait → screenshot → close).

## Provenance

Grew from the find [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser) and the two earlier tools [bweb](https://github.com/kostyk348/bweb) and [btadd](https://github.com/kostyk348/btadd): one binary that gives an agent all three local backends (browser, terminal, museum archive), with MCP schemas generated from Blood types instead of hand-written JSON Schema.

## License

MIT — see [LICENSE](LICENSE).
