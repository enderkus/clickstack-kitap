"""
Basit bir webhook alıcısı: gelen her POST isteğinin gövdesini ekrana yazar.
ClickStack'in alarm bildirimlerini görmek için kullanılır. Yalnızca Python standart kütüphanesi.
"""
import json
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer


class Alici(BaseHTTPRequestHandler):
    def do_POST(self):
        uzunluk = int(self.headers.get("Content-Length", 0))
        govde = self.rfile.read(uzunluk).decode("utf-8", errors="replace")
        zaman = datetime.now(timezone.utc).strftime("%H:%M:%S")
        try:
            govde = json.dumps(json.loads(govde), ensure_ascii=False, indent=2)
        except ValueError:
            pass  # JSON değilse olduğu gibi yaz
        print(f"--- {zaman} UTC  POST {self.path}  ({self.headers.get('Content-Type')})", flush=True)
        print(govde, flush=True)
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"ok")

    def log_message(self, *args):
        pass  # varsayılan erişim log'unu kapat


if __name__ == "__main__":
    print("Webhook alıcısı 9000 numaralı portta dinliyor", flush=True)
    HTTPServer(("0.0.0.0", 9000), Alici).serve_forever()
