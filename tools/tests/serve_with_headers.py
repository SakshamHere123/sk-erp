"""Serve frontend/dist with the headers from vercel.json (for testing the security rules locally).
Local http: 'upgrade-insecure-requests' and HSTS are left out (they only make sense on https)."""
import http.server, json, os, sys
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
H = [h for blk in json.load(open(os.path.join(ROOT, 'vercel.json')))['headers'] for h in blk['headers']]
class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=os.path.join(ROOT, 'frontend', 'dist'), **k)
    def end_headers(self):
        for h in H:
            if h['key'] == 'Strict-Transport-Security': continue
            v = h['value'].replace('; upgrade-insecure-requests', '')
            self.send_header(h['key'], v)
        super().end_headers()
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(('127.0.0.1', int(sys.argv[1]) if len(sys.argv) > 1 else 8766), Handler).serve_forever()
