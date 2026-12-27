"""Records with speech-like sound and checks the finished file. python3 video.py [chromium|webkit] [web folder] [out folder] [chromium path]
   Writes raw.mp4 (as the browser made it) and tidy.mp4 (as the app saves it)."""
import sys,threading,http.server,functools,base64,struct
from playwright.sync_api import sync_playwright
kind,web,out=(sys.argv[1:4]+['chromium','../web','.'][len(sys.argv)-1:])[:3]
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(s,*a):pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=web));threading.Thread(target=srv.serve_forever,daemon=True).start()
MIC="""{const f=async()=>{try{const a=new AudioContext(),o=a.createMediaStreamDestination(),n=a.createOscillator(),g=a.createGain();a.resume().catch(e=>console.log("resume",e));n.frequency.value=220;g.gain.value=0;for(let i=0;i<40;i++){g.gain.setValueAtTime(.006,a.currentTime+i*.5);g.gain.setValueAtTime(0,a.currentTime+i*.5+.3)}n.connect(g);g.connect(o);n.start();window.micCtx=a;console.log("mic given",a.state);return o.stream}catch(e){console.log("mic failed",e.name,e.message);throw e}};const md=window.keepMd=navigator.mediaDevices; /* WebKit forgets changes to an object that nobody holds */for(const o of[md,Object.getPrototypeOf(md)])Object.defineProperty(o,"getUserMedia",{value:f,configurable:true,writable:true});window.micFn=f}"""
GET="""async raw=>{await __t.clip.ready;const a=new Uint8Array(await(raw?__t.clip.blob:__t.clip.b).arrayBuffer());let s='';for(let i=0;i<a.length;i+=8192)s+=String.fromCharCode(...a.subarray(i,i+8192));return btoa(s)}"""
def boxes(d):
    o=0;l=[]
    while o+8<=len(d):
        n,t=struct.unpack('>I4s',d[o:o+8]);n=struct.unpack('>Q',d[o+8:o+16])[0] if n==1 else n
        if n<8:break
        l.append(t.decode('latin1'));o+=n
    return l
with sync_playwright() as p:
    b=p.chromium.launch(args=['--autoplay-policy=no-user-gesture-required'],**({'executable_path':sys.argv[4]} if len(sys.argv)>4 else {})) if kind=='chromium' else p.webkit.launch()
    print(b.version);c=b.new_context(viewport={'width':1180,'height':820},service_workers='block');c.add_init_script("console.log('media',!!navigator.mediaDevices,!!window.MediaRecorder);if(!navigator.mediaDevices)Object.defineProperty(navigator,'mediaDevices',{value:{},configurable:true});"+MIC)
    g=c.new_page();g.on('pageerror',lambda e:print('ERR',e));g.on('console',lambda m:print('CON',m.text));g.goto(f'http://127.0.0.1:{srv.server_port}/');W=g.wait_for_timeout;W(900);g.click('#helpB');W(700)
    g.evaluate('()=>'+MIC);print('own microphone in place',g.evaluate('navigator.mediaDevices.getUserMedia===micFn'))
    g.click('#recB');W(1500);print('recording',g.evaluate('__t.s.rec'),g.inner_text('#toast'))
    for k in range(5):
        g.mouse.move(300,300+k*40);g.mouse.down()
        for i in range(30):g.mouse.move(300+i*15,300+k*40+i%5*4);W(12)
        g.mouse.up();W(500);g.keyboard.press('ArrowRight' if k%2 else 'ArrowLeft')
    g.click('#recB');g.wait_for_function('!!__t.clip',timeout=20000);raw=base64.b64decode(g.evaluate(GET,True));fix=base64.b64decode(g.evaluate(GET,False));print(g.evaluate('__t.clip.blob.type'))
    open(out+'/raw.mp4','wb').write(raw);open(out+'/tidy.mp4','wb').write(fix);print('raw',boxes(raw));print('tidy',boxes(fix))
    r=g.evaluate("""async()=>{const v=document.createElement('video');v.muted=true;v.src=URL.createObjectURL(__t.clip.b);const e=await new Promise(r=>{v.onloadeddata=()=>r('');v.onerror=()=>r(v.error.message||'error');setTimeout(r,8000,'late')});if(e)return[e];const d=v.duration;v.currentTime=d*.7;const s=await new Promise(r=>{v.onseeked=()=>r('');setTimeout(r,8000,'no seek')});return[s,d,v.videoWidth]}""");print('plays',r)
    ok=boxes(fix)==['ftyp','moov','mdat'] and r[0]=='' and r[1]>4;print('ALL PASSED' if ok else 'FAILED');b.close();sys.exit(not ok)
