"""A pretend OpenAI for the self-test. Hears the same sentence every time, or once what was sent to /v1/hear. For an
order it gives the text back as [TEXT IN CAPITALS]. Under /v1/nepali it only knows Nepali. Only on this Mac."""
import base64, hashlib, json, re, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

next_heard = []

class Pretend(BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if "/nepali/" in self.path: # heard in Nepali letters, and left like that by the clean-up
            said = "आज मेरो meeting छ, पछि call गर्छु।"
            reply = {"text": said} if self.path.endswith("/transcriptions") else {"choices": [{"message": {"content": said}, "finish_reason": "stop"}]}
        elif self.path.endswith("/hear"):
            next_heard.append(body.decode()); reply = {}
        elif self.path.endswith("/audio/transcriptions") and next_heard:
            reply = {"text": next_heard.pop()}
        elif b'"json_schema"' in body:
            asked = json.loads(body)["messages"][-1]["content"]
            text = re.search(r"<text from=[^>]*>\n(.*)\n</text>", asked, re.S)
            order = {"place": "clipboard" if "clipboard" in asked.split("</command>")[0] else "replace",
                     "english": "same", "shortening": "same", "text": "[" + (text.group(1).strip().upper() if text else "NEW TEXT") + "]"}
            if "settings" in asked.split("</command>")[0]:
                order = {"place": "settings", "text": "", "english": "on", "shortening": "strong"}
            reply = {"choices": [{"message": {"content": json.dumps(order)}, "finish_reason": "stop"}]}
        elif self.path.endswith("/audio/transcriptions"):
            ok = b'filename="audio.m4a"' in body and b"ftyp" in body
            reply = {"text": "um so let's meet on Tuesday, no, Wednesday at six" if ok else ""}
        elif b"what somebody is saying right now" in body: # one phrase of the live words
            said = re.search(r"<transcript>\s*(.*?)\s*</transcript>", json.loads(body)["messages"][-1]["content"], re.S).group(1)
            reply = {"choices": [{"message": {"content": "in English: " + "".join(c for c in said if ord(c) < 128).strip()}, "finish_reason": "stop"}]}
        else:
            sent = json.loads(body)["messages"]
            marks = (" (English)" if "Write everything in English," in sent[0]["content"] else "") + (" (strong)" if "as short as it can be" in sent[0]["content"] else "")
            ok = "<transcript>" in sent[-1]["content"] and "Do NOT add emojis" in sent[0]["content"]
            reply = {"choices": [{"message": {"content": " ".join(["Let's meet on Wednesday at 6."] * max(1, sent[-1]["content"].count("Tuesday"))) + marks if ok else "WRONG REQUEST"}, "finish_reason": "stop"}]}
        data = json.dumps(reply).encode()
        self.send_response(200); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        """The live words: one more word for every tenth of a second of sound, if the settings were right."""
        if not self.path.startswith("/v1/realtime?intent=transcription") or "Bearer " not in self.headers.get("Authorization", ""):
            self.send_error(400); return
        accept = base64.b64encode(hashlib.sha1((self.headers["Sec-WebSocket-Key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        self.wfile.write(f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n".encode())
        self.close_connection = True
        # What the recording will be heard as too, when a test asked for that
        said = next_heard[-1] if next_heard else "um so let's meet on Tuesday, no, Wednesday at six"
        words, ready = said.split(), False
        def tell(kind, **more):
            data = json.dumps({"type": "conversation.item.input_audio_transcription." + kind, "item_id": "a", **more}).encode()
            self.wfile.write(bytes([0x81, len(data)] if len(data) < 126 else [0x81, 126, len(data) >> 8, len(data) & 255]) + data)
        while True:
            head = self.rfile.read(2)
            if len(head) < 2 or head[0] & 15 == 8: return
            size = head[1] & 127
            if size > 125: size = int.from_bytes(self.rfile.read(2 if size == 126 else 8), "big")
            mask = self.rfile.read(4)
            event = json.loads(bytes(b ^ mask[i % 4] for i, b in enumerate(self.rfile.read(size))))
            if event["type"] == "session.update":
                sound = event["session"]["audio"]["input"]
                ready = sound["format"]["rate"] == 24000 and sound["transcription"]["model"] == "gpt-live-transcribe"
            elif event["type"] == "input_audio_buffer.append" and ready and words and len(base64.b64decode(event["audio"])) == 4800:
                tell("delta", delta=words.pop(0) + (" " if words else ""))
            elif event["type"] == "input_audio_buffer.commit" and ready:
                tell("completed", transcript=said)
    def log_message(self, *args): pass

server = ThreadingHTTPServer(("127.0.0.1", 0), Pretend)
open(sys.argv[1], "w").write(str(server.server_port))
server.serve_forever()
