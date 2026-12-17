"""Small scripted JSON-RPC peer, only for the native LSP behavior suite.

Start as: python3 lsp-probe.py utf-16 path-to-secondary-file
The real clangd and Pyright tests are separate (lsp-servers.lua).
"""
import json
import pathlib
import sys

source = sys.stdin.buffer
sink = sys.stdout.buffer
encoding = sys.argv[1]
target = pathlib.Path(sys.argv[2])
other_uri = target.as_uri()
doc = None
pending = []

def position(line, text):
    size = {"utf-16": len(text.encode("utf-16-le"))//2, "utf-32": len(text), "utf-8": len(text.encode())}
    return {"line":line, "character":size[encoding]}

def span(line, prefix):
    return {"start":position(line,prefix), "end":position(line,prefix+"a")}

def send(msg_id, result=None, error=None):
    payload = {"jsonrpc":"2.0","id":msg_id}
    if error is not None:
        payload["error"] = error
    else:
        payload["result"] = result
    body = json.dumps(payload).encode()
    sink.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
    sink.flush()

def symbol(name, kind, row, head, children=None):
    item = {"kind":kind, "name":name, "range":span(row,head), "selectionRange":span(row,head)}
    if children is not None:
        item["children"] = children
    return item

def call(name, head):
    return dict(symbol(name,12,0,head), uri=doc, detail="method "+name)

while True:
    size=0
    while True:
        line=source.readline()
        if not line:
            sys.exit(0)
        if line in (b"\n", b"\r\n"):
            break
        key, value = line.split(b":",1)
        if key.lower() == b"content-length":
            size = int(value.strip())
    msg=json.loads(source.read(size))
    method=msg.get("method")
    params=msg.get("params") or {}
    if method == "exit":
        break
    if method == "textDocument/didOpen" and doc is None:
        doc=params["textDocument"]["uri"]
    if "id" not in msg:
        continue
    ident=msg["id"]
    spot={"uri":doc, "range":span(0,"🙂 ")}
    alternate={"uri":other_uri,"range":span(0,"α🙂界 ")}
    result=None
    if method == "initialize":
        result={"capabilities":{
          "textDocumentSync":1,"positionEncoding":encoding,
          "definitionProvider":True,"typeDefinitionProvider":True,"referencesProvider":True,
          "documentSymbolProvider":True,"workspaceSymbolProvider":True,"callHierarchyProvider":True}}
    elif method == "textDocument/definition":
        result={"targetUri":other_uri, "targetSelectionRange":alternate["range"],
                "targetRange":span(0,""), "originSelectionRange":spot["range"]}
    elif method == "textDocument/typeDefinition":
        result=spot
    elif method == "textDocument/references":
        if params["textDocument"]["uri"] != doc or params["position"] != position(0,"🙂 "):
            send(ident,error={"code":-32000,"message":"wrong source buffer or source position"})
            continue
        result=[spot,alternate] if params["context"]["includeDeclaration"] else [alternate]
    elif method == "textDocument/documentSymbol":
        result=[symbol("Parent",5,0,"🙂 ",[symbol("Child",6,1,"π "),symbol("First",6,0,"🙂 ")])]
    elif method == "workspace/symbol":
        query=params["query"]
        if query=="error":
            send(ident,error={"code":-32000,"message":"demonstration failure"})
            continue
        if query=="stale":
            pending.append(ident)
            continue
        result=[{"name":query or "External", "kind":12,"location":alternate}]
        for req in pending:
            send(req,[{"name":"STALE", "kind":12, "location":spot}])
        pending=[]
    elif method == "textDocument/prepareCallHierarchy":
        result=[call("one",""),call("two","🙂 ")]
    elif method in ("callHierarchy/incomingCalls", "callHierarchy/outgoingCalls"):
        key="from" if method.endswith("incomingCalls") else "to"
        who=params["item"]
        result=[{key:who,"fromRanges":[span(0,"🙂 "),span(1,"π ")]}]
    send(ident,result)
