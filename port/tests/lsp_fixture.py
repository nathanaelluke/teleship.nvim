"""A tiny deterministic, local JSON-RPC LSP fixture for real editor tests."""
import json
import sys

source = sys.stdin.buffer
sink = sys.stdout.buffer
current_uri = None
point = {"line": 0, "character": 3}
range_at_point = {"start": point, "end": {"line": 0, "character": 4}}
file_contents = {"line": 0, "character": 0}

def reply(message):
    body = json.dumps(message, ensure_ascii=False).encode()
    sink.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
    sink.flush()

while True:
    headers = {}
    while (line := source.readline()) not in (b"\r\n", b"\n", b""):
        key, val = line.split(b":", 1)
        headers[key.lower()] = val.strip()
    if not line or b"content-length" not in headers:
        break
    message = json.loads(source.read(int(headers[b"content-length"])))
    method = message.get("method")
    params = message.get("params") or {}
    if method == "exit":
        break
    if method == "textDocument/didOpen":
        current_uri = params["textDocument"]["uri"]
    if "id" not in message:
        continue
    uri = params.get("textDocument", {}).get("uri", current_uri)
    location = {"uri": uri, "range": range_at_point}
    hierarchical = {"name": "sample", "kind": 12, "uri": uri,
                    "range": range_at_point, "selectionRange": range_at_point}
    result = None
    if method == "initialize":
        result = {"capabilities": {
            "textDocumentSync": 1, "positionEncoding": "utf-16",
            "definitionProvider": True, "typeDefinitionProvider": True,
            "implementationProvider": True, "referencesProvider": True,
            "documentSymbolProvider": True, "workspaceSymbolProvider": True,
            "callHierarchyProvider": True}}
    elif method in ("textDocument/definition", "textDocument/typeDefinition",
                     "textDocument/implementation", "textDocument/references"):
        result = [location, location]
    elif method == "textDocument/documentSymbol":
        result = [{"name": "sample", "kind": 12, "range": range_at_point, "selectionRange": range_at_point}]
    elif method == "workspace/symbol":
        result = [{"name": "sample", "kind": 12, "location": location}]
    elif method == "textDocument/prepareCallHierarchy":
        result = [hierarchical]
    elif method == "callHierarchy/incomingCalls":
        prepared = params["item"]
        result = [{"from": prepared, "fromRanges": [range_at_point]}]
    elif method == "callHierarchy/outgoingCalls":
        prepared = params["item"]
        result = [{"to": prepared, "fromRanges": [range_at_point]}]
    reply({"jsonrpc": "2.0", "id": message["id"], "result": result})
