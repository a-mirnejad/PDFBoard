"""Serves the web app for the iPad test and writes down what the page reports about itself."""
import http.server, sys, time
HOOK = b"""<script>{const L=[],S=document.getElementById('stage');for(const t of['pointerdown','pointerup','pointercancel'])S.addEventListener(t,e=>L.push([t,e.pointerType,e.pointerId,Math.round(e.clientX),Math.round(e.clientY),e.width,e.height].join(' ')),true);
for(const t of['touchstart','touchend','touchcancel','dblclick'])addEventListener(t,e=>L.push('  raw '+t+' '+Math.round(e.timeStamp)+' '+(e.touches?e.touches.length+' prevented '+e.defaultPrevented:'')),{capture:true,passive:true});
addEventListener('error',e=>L.push('ERROR '+e.message));let was='';setInterval(()=>{let s='';try{s=JSON.stringify(__t.s)+' '+document.body.className+' toast:'+(document.getElementById('toast').hidden?'':document.getElementById('toast').textContent)+' clip:'+(__t.clip?__t.clip.b.size+' '+__t.clip.b.type:'')+' size:'+innerWidth+'x'+innerHeight+' mode:'+['fullscreen','standalone','minimal-ui','browser'].filter(m=>matchMedia('(display-mode:'+m+')').matches)+' standalone:'+navigator.standalone+' top:'+getComputedStyle(document.documentElement).getPropertyValue('--top')}catch(e){s='X '+e}if(s!==was||L.length){was=s;fetch('/log',{method:'POST',body:L.splice(0).join('\\n')+'\\n  '+s})}},300)}</script>"""
# While OLD is set, an earlier version of the app is served, as if it had been installed back then.
STATE = {'dir': sys.argv[2] if len(sys.argv) > 2 else sys.argv[1], 'css': ''}
TRY = {
    'now': b'',
    'gap': b'<style>.inst #ui{padding-top:44px}</style>',
    'scroll': b'<style>html,body{overflow:visible!important;height:auto!important;min-height:100%}</style>',
    'sticky': b'<style>#ui{position:sticky!important}html,body{overflow:visible!important}</style>',
    'strip': b'<style>.inst #edge{display:block!important;height:48px;background:#17181c!important;z-index:4!important}</style>',
}
class H(http.server.SimpleHTTPRequestHandler):
    def do_POST(self):
        print(time.strftime('%M:%S'), self.rfile.read(int(self.headers['Content-Length'])).decode().strip(), flush=True)
        self.send_response(204); self.end_headers()
    def do_GET(self):
        if self.path.startswith('/use/'):
            STATE.update(dir=sys.argv[1], css=self.path[5:]); print('USE', STATE['css'], flush=True)
            self.send_response(204); self.end_headers()
        elif self.path.split('?')[0] in ('/', '/index.html'):
            b = open(STATE['dir'] + '/index.html', 'rb').read().replace(b'</head>', TRY.get(STATE['css'], b'') + b'</head>').replace(b'</body>', HOOK + b'</body>').replace(b'from-mid.t<400', b'from-mid.t<900')  # XCTest taps slower than a hand
            self.send_response(200); self.send_header('Content-Type', 'text/html; charset=utf-8'); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
        else:
            self.directory = STATE['dir']; super().do_GET()
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(('', 8200), H).serve_forever()
