# AuraLab Backend — iOS Integration Guide

This document describes everything the iOS AR app (`AuraLabSensor` / `AssistantClient.swift`)
needs in order to talk to the AuraLab backend. The backend is a **FastAPI** service that fronts
a Groq LLM with manual-grounded retrieval. The app is a pure HTTP client: it sends a question
(plus the component the user is currently pointing at) and receives a short spoken answer plus an
optional component to highlight on the AR view.

---

## 1. Connection basics

| Property | Value |
|---|---|
| Protocol | HTTP/1.1, JSON over `POST` |
| Default port | `8000` |
| Bind address | `0.0.0.0` (all interfaces) so other devices on the LAN can reach it |
| Primary endpoint | `POST /query` |
| Health check | `GET /health` |
| Interactive docs | `GET /docs` (Swagger UI), `GET /openapi.json` (machine-readable spec) |
| Content type | `application/json` (request and response) |
| Max request body | 2 MB (larger → `413`) |

### Base URL

The app must point at the machine running the backend. During development that is the developer's
Mac on the local network:

```
http://<MAC_LAN_IP>:8000
```

Find the Mac's LAN IP with `ipconfig getifaddr en0` (Wi-Fi) or `ipconfig getifaddr en1`.
Example: `http://192.168.1.42:8000`.

The full assistant URL the app calls is therefore:

```
http://192.168.1.42:8000/query
```

### Configuring the endpoint in the app

`AssistantClient.swift` reads the endpoint from the `AssistantEndpoint` `UserDefaults` key and
defaults to a placeholder. **It will not work until this is set.** Set it to the full `/query` URL:

```swift
UserDefaults.standard.set("http://192.168.1.42:8000/query", forKey: "AssistantEndpoint")
```

### iOS networking requirements

- **Local Network permission**: connecting to a LAN IP triggers the iOS local-network prompt. The
  app already declares the usage string in build settings; make sure the user allows it.
- **App Transport Security (ATS)**: plain `http://` to a local IP is blocked by default. For local
  development add an ATS exception (e.g. `NSAllowsLocalNetworking = true`) in `Info.plist`, or put
  the backend behind HTTPS for production.
- CORS is **not** relevant — that only applies to web browsers, not native URLSession calls.

---

## 2. The contract

### Request — `POST /query`

```json
{
  "message": "What does this chip do?",
  "highlight": "SoC"
}
```

| Field | Type | Required | Rules |
|---|---|---|---|
| `message` | string | yes | The user's question. Must be non-empty (whitespace-only is rejected). Sent as recognized text — speech-to-text happens **on the device**, not on the server. |
| `highlight` | string or null | no | The component the user is currently pointing at, or `null`. Must be a valid catalog id (see §4). Case/format tolerant (`"soc"` → `"SoC"`). Invalid values are rejected. |

`highlight` is *context* — it tells the model what the user is looking at so phrases like
"what does **this** do?" resolve correctly. Send `null` (or omit it) when nothing is pointed at.

### Response

```json
{
  "response": "Those are the two USB ports on the right edge of the board.",
  "highlight_components": ["USB_1", "USB_2"],
  "highlight_component": "USB_1"
}
```

| Field | Type | Meaning |
|---|---|---|
| `response` | string | A short, spoken-friendly answer (1–3 sentences, no markdown/symbols), suitable for text-to-speech readout. |
| `highlight_components` | array of strings | Every component the app should make glow **simultaneously** on the AR view, held together as one highlight for the duration of the spoken answer. Empty array `[]` if none. Each entry is one of the catalog ids in §4. |
| `highlight_component` | string or null | **Legacy.** The first id of `highlight_components`, or `null`. Kept only for backward compatibility; new clients should read `highlight_components`. |

The app should read `highlight_components` and, if non-empty, call its programmatic
multi-highlight (`highlightComponents(ids:)`) to glow that whole set together. A single-part
answer returns a one-element array (e.g. `["SoC"]`). Older clients that still read the scalar
`highlight_component` keep working, but only see the first component.

---

## 3. When `highlight_components` is set

The backend decides this automatically via an LLM tool. It returns the component(s) to highlight
whenever pointing the user at a part helps, including when the user:

- explicitly asks to highlight / show / point to / find component(s),
- asks **where** something is or says they can't find it,
- asks **how** to do a task that involves specific port(s), header(s), or chip(s).

It highlights **all** components the answer is actually about and glows them together — e.g. a
question about both USB ports returns `["USB_1", "USB_2"]`. For a general question with no specific
part involved, `highlight_components` is `[]`.

---

## 4. Component catalog (the vocabulary)

Both `highlight` (request) and `highlight_component` (response) use this exact set of ids — the
same node names the AR mesh uses:

```
SoC, WirelessChip, EthernetController, Ethernet, USB_1, USB_2, HDMI,
3.5AV, MicroUSB, SDCard, DSI_DP, CSI, PoE_Header, GPIO
```

Sending any other value in `highlight` returns a `422`. The server normalizes loose forms
(case, spaces, underscores, dots) to the canonical id before validating.

---

## 5. Error responses

| HTTP status | When | Body shape |
|---|---|---|
| `200` | Success | `{ "response": "...", "highlight_component": ... }` |
| `422` | Invalid request (empty `message`, bad `highlight` id, malformed JSON) | `{ "error": "Validation failed", "details": [...] }` |
| `413` | Request body larger than 2 MB | `{ "error": "Request body too large" }` |
| `500` | Unexpected server error | `{ "response": "Sorry, something went wrong on the server.", "highlight_component": null }` |
| `502` | LLM provider (Groq) error — bad key, rate limit, quota | `{ "detail": "LLM provider error (...): ..." }` |

Note that `500` is returned in the **same shape** as a success body, so the app can decode and
speak it directly without special handling. For `422`/`502` the body differs; the app should treat
any non-`200` as a failure and surface a friendly message.

---

## 6. Examples

### curl

```bash
# Pointing at the SoC and asking about it
curl -s -X POST http://192.168.1.42:8000/query \
  -H "Content-Type: application/json" \
  -d '{"message":"what does this chip do?","highlight":"SoC"}'

# No component pointed at; asking where something is
curl -s -X POST http://192.168.1.42:8000/query \
  -H "Content-Type: application/json" \
  -d '{"message":"where do I plug in the camera?","highlight":null}'

# Health check
curl -s http://192.168.1.42:8000/health
# -> {"status":"ok"}
```

### Swift (URLSession)

```swift
struct AssistantRequest: Encodable {
    let message: String
    let highlight: String?
}

struct AssistantResponse: Decodable {
    let response: String
    let highlight_components: [String]?   // preferred: glow these together
    let highlight_component: String?      // legacy single-id fallback

    // The set of components to highlight, preferring the array and falling
    // back to the legacy scalar so this decodes against either backend.
    var componentsToHighlight: [String] {
        if let ids = highlight_components, !ids.isEmpty { return ids }
        if let id = highlight_component { return [id] }
        return []
    }
}

func ask(_ message: String, highlight: String?) async throws -> AssistantResponse {
    let endpoint = UserDefaults.standard.string(forKey: "AssistantEndpoint")
        ?? "http://192.168.1.42:8000/query"
    var req = URLRequest(url: URL(string: endpoint)!)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONEncoder().encode(
        AssistantRequest(message: message, highlight: highlight)
    )

    let (data, resp) = try await URLSession.shared.data(for: req)
    guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
        throw URLError(.badServerResponse)
    }
    return try JSONDecoder().decode(AssistantResponse.self, from: data)
}

// Usage after speech recognition produces `transcript`:
let answer = try await ask(transcript, highlight: currentlyPointedComponentId)
speak(answer.response)                        // text-to-speech
let ids = answer.componentsToHighlight        // glow the part(s) on the AR view
if !ids.isEmpty {
    cameraPipelineManager.highlightComponents(ids: ids)   // all glow together
}
```

---

## 7. Running the backend

```bash
cd python_backend
source .venv/bin/activate
pip install -r requirements.txt          # first time / after dependency changes

# Set the Groq key in .env:  GROQ_API_KEY=gsk_...

uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

- The vector store (`app/vectorstore/chroma_db/`) is pre-populated; re-ingest only when manuals
  change: `python -m app.vectorstore.ingest_manuals`.
- The Mac and the iPad must be on the **same network**, and any firewall must allow inbound
  connections on port 8000.
- To change the port, change the `--port` flag and update the `AssistantEndpoint` in the app to
  match.

---

## 8. Request flow (what happens server-side)

1. App sends `{ message, highlight }` to `POST /query`.
2. Backend resolves a "focus" component (from `highlight`, or inferred from the message text),
   retrieves grounding chunks from the Raspberry Pi manuals, and ranks them.
3. The Groq LLM has two tools: `web_search` (to look up supplementary info online when the manual
   evidence is thin) and `highlight_component` (to pick a part to glow). It grounds the answer in
   the manuals, optionally augments it with web results, and fuses everything into one concise
   spoken answer.
4. Backend returns `{ response, highlight_component }`.

The app stays a thin client: do speech recognition locally, send text, speak the `response`, and
glow `highlight_component` if present.
