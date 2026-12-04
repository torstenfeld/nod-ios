"""Reads JSON on stdin, writes it redacted to stdout. Usage: python -I redact.py"""
import json
import re
import sys

KEYS = {"text", "displayText", "body", "title", "value", "label", "name", "caption", "prompt",
        "result", "now", "summary", "question", "audioCaption", "replyQuote"}
# also free text the brief's list misses but that is private
EXTRA = {"doneWhen", "messagePreview", "messageText", "error", "reason", "failure", "decline",
         "cardQuestion", "description", "sub", "detail", "note", "step", "subject", "usernameHint",
         "steps", "who", "via", "watch", "rules", "notificationRule", "accountName", "accountEmail", "model", "tool", "site", "sourceUrl", "alt"}
KEEP_EXTRA = {"model", "tool"}  # identifiers, not private
EXTRA -= KEEP_EXTRA
counter = 0


def redact(node, key=None):
    global counter
    if isinstance(node, dict):
        return {k: redact(v, k) for k, v in node.items()}
    if isinstance(node, list):
        return [redact(v, key) for v in node]
    if isinstance(node, str) and key is not None:
        if key in KEYS or key in EXTRA:
            counter += 1
            return f"redacted-{counter}"
        if key in {"url", "link", "open", "browserUrl", "webhookUrl", "logoUrl"} and not node.startswith("/"):
            return "https://example.com/redacted"
        if key == "text" or re.search(r"@\w+\.\w+", node):
            counter += 1
            return f"redacted-{counter}"
    return node


json.dump(redact(json.load(sys.stdin)), sys.stdout, indent=2, ensure_ascii=False)
sys.stdout.write("\n")
