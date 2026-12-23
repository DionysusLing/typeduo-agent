"""One-shot MCP fixture. The harness binds a single synthetic background draft."""
import json
import re
import subprocess
import sys
from pathlib import Path

exe = Path.home() / "Applications/TypeDuo Agent Beta.app/Contents/MacOS/TypeDuoBeta"

def serve(target):
    if not re.fullmatch(r"TDRun-[a-f0-9]{12}\.txt", target):
        raise ValueError("Expected a fresh lab filename")
    used = False
    with subprocess.Popen([exe, "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True, encoding="utf-8") as server:
        for line in sys.stdin:
            req = json.loads(line)
            method = req.get("method")
            if method == "tools/call":
                params = req.get("params", {})
                args = params.get("arguments")
                if (used or params.get("name") != "verified_input" or not isinstance(args, dict)
                    or set(args) != {"name", "text"} or args["name"] != target
                    or not isinstance(args["text"], str) or not args["text"]):
                    print(json.dumps(dict(jsonrpc="2.0", id=req.get("id"),
                                          error=dict(code=-32602, message="Stop: outside this test"))), flush=True)
                    continue
                used = True
                args.update(app="TextEdit", scope="background", device="local", action="empty")
            server.stdin.write(json.dumps(req) + "\n")
            server.stdin.flush()
            if "id" not in req:
                continue
            res = json.loads(server.stdout.readline())
            if method == "tools/list" and "result" in res:
                tools = res["result"]["tools"]
                tool = next(t for t in tools if t["name"] == "verified_input")
                tool["description"] = ("Fill and verify a user-specified empty local TextEdit "
                                       "Beta .txt draft in the background. Use once. Stop on failure.")
                schema = tool["inputSchema"]
                schema["required"] = ["name", "text"]
                schema["properties"] = {k: schema["properties"][k] for k in schema["required"]}
                res["result"]["tools"] = [tool]
            print(json.dumps(res), flush=True)

if __name__ == "__main__":
    serve(sys.argv[1])
