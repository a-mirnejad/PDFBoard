"""Serves the web app for the iPad test and writes down what the page reports about itself."""
import http.server, functools, sys, time
HOOK = b"""<script>{const L=[],S=document.getElementById('stage');for(const t of['pointerdown','pointerup','pointercancel'])S.addEventListener(t,e=>L.push([t,e.pointerType,e.pointerId,Math.round(e.clientX),Math.round(e.clientY),e.width,e.height].join(' ')),true);
addEventListener('error',e=>L.push('ERROR '+e.message));let was='';setInterval(()=>{let s='';try{s=JSON.stringify(__t.s)+' '+document.body.className+' toast:'+(document.getElementById('toast').hidden?'':document.getElementById('toast').textContent)+' clip:'+(__t.clip?__t.clip.b.size+' '+__t.clip.b.type:'')+' size:'+innerWidth+'x'+innerHeight+' standalone:'+navigator.standalone+' top:'+getComputedStyle(document.documentElement).getPropertyValue('--top')}catch(e){s='X '+e}if(s!==was||L.length){was=s;fetch('/log',{method:'POST',body:L.splice(0).join('\\n')+'\\n  '+s})}},300)}</script>"""
class H(http.server.SimpleHTTPRequestHandler):
    def do_POST(self):
        print(time.strftime('%M:%S'), self.rfile.read(int(self.headers['Content-Length'])).decode().strip(), flush=True)
        self.send_response(204); self.end_headers()
    def do_GET(self):
        if self.path.split('?')[0] in ('/', '/index.html'):
            b = open(sys.argv[1] + '/index.html', 'rb').read().replace(b'</body>', HOOK + b'</body>')
            self.send_response(200); self.send_header('Content-Type', 'text/html; charset=utf-8'); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
        else: super().do_GET()
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(('', 8200), functools.partial(H, directory=sys.argv[1])).serve_forever()
