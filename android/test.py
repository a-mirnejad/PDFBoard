"""Uses the debug app in an emulator with a real stylus and finger input, and checks what the page reports.
Needs adb and pip package websocket-client. Usage: python test.py app-debug.apk file.pdf out"""
import json, os, re, subprocess, sys, time, urllib.request
import websocket
APK, PDF, OUT = sys.argv[1:4]
ID = 'io.github.a_mirnejad.pdfboard.test'
ACT = ID + '/io.github.a_mirnejad.pdfboard.MainActivity'
os.makedirs(OUT, exist_ok=True)
failed = []
def adb(*a, raw=False):
    r = subprocess.run(['adb', *a], capture_output=True)
    return r.stdout if raw else (r.stdout + r.stderr).decode(errors='replace').strip()
def sh(c): return adb('shell', c)
def check(name, good, extra=''):
    print('ok  ' if good else 'BAD ', name, extra, flush=True)
    if not good: failed.append(name)
def crash(t, e, b):
    print(e); shot('99-error'); print(sh('logcat -d | grep -E "pdfboard|chromium|AndroidRuntime|DEBUG|lowmemory|Killing" | tail -60')); sys.__excepthook__(t, e, b)
sys.excepthook = crash
class Page:
    """The page inside the app, through Android's own inspector (debug builds only)."""
    def __init__(self):
        for _ in range(60):
            pid = sh('pidof ' + ID)
            if pid and 'webview_devtools_remote_' + pid in sh('cat /proc/net/unix'): break
            time.sleep(1)
        adb('forward', 'tcp:9222', 'localabstract:webview_devtools_remote_' + pid)
        for _ in range(30):
            try:
                t = [x for x in json.load(urllib.request.urlopen('http://127.0.0.1:9222/json')) if x['type'] == 'page'][0]; break
            except Exception: time.sleep(1)
        self.ws = websocket.create_connection(t['webSocketDebuggerUrl'], suppress_origin=True, timeout=60); self.n = 0
    def js(self, code):
        self.n += 1
        self.ws.send(json.dumps({'id': self.n, 'method': 'Runtime.evaluate', 'params': {'expression': code, 'awaitPromise': True, 'returnByValue': True, 'userGesture': True}}))
        while True:
            m = json.loads(self.ws.recv())
            if m.get('id') == self.n:
                if 'result' not in m: raise RuntimeError(m)
                return m['result']['result'].get('value', m['result'].get('exceptionDetails'))
    def st(self): return self.js('__t.s')
def shot(n): open(f'{OUT}/{n}.png', 'wb').write(adb('exec-out', 'screencap', '-p', raw=True))

# Google's service restarts itself soon after the first start of an emulator and takes every app that uses it along
last, since, begun = None, time.time(), time.time()
while time.time() - since < 45 and time.time() - begun < 240:
    pid = sh('pidof com.google.android.gms.persistent')
    if pid != last: last, since = pid, time.time()
    time.sleep(3)
print(adb('install', '-r', APK)); print('Android', sh('getprop ro.build.version.release'), sh('wm size'), sh('wm density')); print(sh('dumpsys webviewupdate | grep -i "current webview"'))
sh('pm grant ' + ID + ' android.permission.RECORD_AUDIO'); sh('wm size ' + os.environ.get('SIZE', '1280x800')); sh('wm density 160'); sh('settings put system accelerometer_rotation 0'); sh('settings put global hide_error_dialogs 1'); sh('settings put secure immersive_mode_confirmations confirmed')
adb('push', PDF, '/sdcard/Download/lesson.pdf'); print(sh('content call --method scan_volume --uri content://media --arg external_primary')); time.sleep(3)
row = re.search(r'_id=(\d+)', sh("content query --uri content://media/external/file --projection _id:_display_name --where \"_display_name='lesson.pdf'\""))
sh('am start -W -n ' + ACT); p = Page(); time.sleep(4)
print(p.js('navigator.userAgent')); check('page starts, secure', p.js('isSecureContext') and p.st()['home']); time.sleep(3); shot('00-language')
check('asks for the language on the first start', p.js("!document.getElementById('lang').hidden"))
for _ in range(12):  # a slow emulator may still show a message of its own over the app
    b = p.js("(()=>{const r=document.querySelector('[data-l=fa]').getBoundingClientRect();return[r.left+r.width/2,r.top+r.height/2,devicePixelRatio,innerHeight]})()")
    size = re.findall(r'(\d+)x(\d+)', sh('wm size'))[-1]; bar = 24 if '1280' in size else 52  # height of the status bar in the test sizes
    sh(f'input touchscreen tap {int(b[0] * b[2])} {int(b[1] * b[2] + bar)}'); time.sleep(3)
    if p.js("document.getElementById('lang').hidden"): break
check('Persian after touching it', p.js("document.documentElement.dir==='rtl'&&document.getElementById('openB').textContent.includes('باز کردن')&&document.fonts.check('16px Vazirmatn','س')")); shot('01-home')
print('formats', p.js("['avc1.640028,mp4a.40.2','avc1.42E01F,mp4a.40.2','avc1.640028,opus','avc1.42E01F,opus','vp9,opus'].map(c=>'mp4 '+c+' '+MediaRecorder.isTypeSupported('video/mp4;codecs='+c)).concat(['h264','vp8','vp9'].map(c=>'webm '+c+' '+MediaRecorder.isTypeSupported('video/webm;codecs='+c))).join(' | ')"))
print(sh(f"am start -W -n {ACT} -a android.intent.action.VIEW -t application/pdf --grant-read-uri-permission -d content://media/external/file/{row[1] if row else 0}")); time.sleep(5)
s = p.st(); print(s); opened = not s['home']; check('PDF opened from another app', opened and s['n'] > 1)
if not opened: p.js("document.getElementById('n169').click()"); time.sleep(1); p.js("document.getElementById('addB').click();document.getElementById('addB').click();__t.s"); [p.js("document.getElementById('prevB').click()") for _ in range(2)]; time.sleep(1)
def box():
    b = p.js("(()=>{const r=document.getElementById('sheet').getBoundingClientRect();return[r.left,r.top,r.width,r.height,devicePixelRatio,innerWidth,innerHeight,document.body.className]})()")
    full = 'full' in b[7]; ins = 0
    d = b[4]; real = [int(x) for x in re.findall(r'(\d+)x(\d+)', sh('wm size'))[-1]]
    w, h = b[5] * d, b[6] * d; W, H = (max(real), min(real)) if w > h else (min(real), max(real))
    top = 0 if full else p.top; return lambda x, y: (int(p.left * (not full) + (b[0] + b[2] * x) * d), int(top + (b[1] + b[3] * y) * d))
# where the web view starts on the screen
def place():
    p.js("window.__xy=null;addEventListener('pointerdown',e=>window.__xy=[e.clientX*devicePixelRatio,e.clientY*devicePixelRatio,e.pointerType,e.pressure,e.width,e.height],true)")
place(); xy = None
for _ in range(12):  # a slow emulator may still show a message of its own over the app
    sh('input touchscreen tap 200 500'); time.sleep(2); xy = p.js('__xy')
    if xy: break
p.left, p.top = 200 - xy[0], 500 - xy[1]; print('web view starts at', p.left, p.top, xy); time.sleep(1)
p.js("document.querySelector('[data-t=pen]').click()")
g = box(); c0 = p.st()['cur']
def pen(x0, y0, x1, y1, ms=400): a, b = box()(x0, y0), box()(x1, y1); sh(f'input stylus swipe {a[0]} {a[1]} {b[0]} {b[1]} {ms}')
def finger(x0, y0, x1=None, y1=None, ms=120):
    a = box()(x0, y0)
    if x1 is None: sh(f'input touchscreen tap {a[0]} {a[1]}')
    else: b = box()(x1, y1); sh(f'input touchscreen swipe {a[0]} {a[1]} {b[0]} {b[1]} {ms}')
[(p.js("document.getElementById('prevB').click()"), time.sleep(.3)) for _ in range(p.st()['cur'])]; c0 = 0; n = p.st()['st']; pen(.2, .3, .8, .35); pen(.2, .5, .8, .55); time.sleep(.5); s = p.st(); check('stylus writes', s['st'] == n + 2 and s['cur'] == c0, str(s) + str(p.js('__xy')))
time.sleep(1.2); c = p.st()['cur']; finger(.9, .5); time.sleep(.6); check('finger tap: next page', p.st()['cur'] == c + 1, str(p.js('__xy')))
finger(.8, .5, .3, .5); time.sleep(.6); check('swipe left: next page', p.st()['cur'] == c + 2)
finger(.3, .5, .8, .5); time.sleep(.6); check('swipe right: back', p.st()['cur'] == c + 1); finger(.1, .5); time.sleep(.6); check('finger tap: previous page', p.st()['cur'] == c)
p.js("window.__ev=[];for(const k of ['pointerdown','pointerup','pointercancel'])addEventListener(k,e=>window.__ev.push([k,e.pointerType,e.button,Math.round(e.clientX),Math.round(e.clientY),window.__t.s.cur,window.__t.s.shown,Math.round(performance.now())]),true)")
for wait in (0, 0, 0, .6, .6, .6, 2, 2, 2):
    p.js("document.querySelector('[data-t=pen]').click()"); finger(.9, .5); time.sleep(1); finger(.1, .5); time.sleep(wait)
    p.js("document.querySelector('[data-t=er]').click();document.querySelector('[data-e=\"1\"]').click()"); n = p.st(); p.js("window.__ev=[]"); pen(.5, .2, .5, .7); time.sleep(.5); m = p.st()
    print('DIAG', wait, 'before', n['st'], n['cur'], n['shown'], 'after', m['st'], m['cur'], m['shown'], p.js('__ev')); p.js("document.getElementById('undoB').click()"); time.sleep(.3)
    while p.st()['st'] > 2: p.js("document.getElementById('undoB').click()"); time.sleep(.3)
p.js("document.querySelector('[data-t=er]').click();document.querySelector('[data-e=\"1\"]').click()"); n = p.st()['st']; pen(.5, .2, .5, .7); time.sleep(.5); check('eraser: only the touched part', p.st()['st'] == n + 2, str(p.st()))
p.js("document.querySelector('[data-t=pen]').click()"); shot('02-page')
p.js("document.querySelector('[data-t=laser]').click()"); p.js("document.getElementById('fullB').click()"); time.sleep(4)
b = p.js('[innerWidth*devicePixelRatio,innerHeight*devicePixelRatio]'); real = [int(x) for x in re.findall(r'(\d+)x(\d+)', sh('wm size'))[-1]]; check('full screen covers the display', abs(b[0] * b[1] - real[0] * real[1]) < real[0] * 8, f'{b} {real}'); shot('03-full')
mic = p.js("Promise.race([navigator.mediaDevices.getUserMedia({audio:true}).then(async s=>{const t=s.getTracks()[0];for(let i=0;i<30&&t.muted;i++)await new Promise(r=>setTimeout(r,200));const m=t.muted;t.stop();return m?'muted':'answers'},e=>e.name),new Promise(r=>setTimeout(r,15000,'silent'))])")
print('microphone', mic, '|', sh('dumpsys audio | grep -iE "input|mic" | head -5'))
if mic != 'answers': p.js("document.getElementById('micB').click()")
def record():
    p.js("document.getElementById('recB').click()"); [time.sleep(1) for _ in range(45) if not p.st()['rec']]; time.sleep(1)
for round_ in range(4):
    try: record(); break
    except websocket.WebSocketException:  # the emulator's own video encoder can crash the page; the app must recover by itself
        time.sleep(8); left, top = p.left, p.top; p = Page(); time.sleep(4); p.left, p.top = left, top
        s = p.st(); print('the page crashed;', s, p.js("JSON.stringify(JSON.parse(localStorage.getItem('pdfboard')).bad)")); check('back in the same file after a crash', not s['home'] and s['st'] == 4)
        p.js("document.querySelector('[data-t=laser]').click()"); p.js("document.getElementById('fullB').click()"); time.sleep(3)
pass; print('probes', p.js('__t.probes')); print('chosen', p.js("JSON.parse(localStorage.getItem('pdfboard')).codec?.t")); check('recording runs', p.st()['rec'], str(p.js("document.getElementById('toast').textContent")))
t0 = time.time(); p.js('window.__a=Date.now()')
for i in range(6): pen(.2, .3 + i * .1, .8, .35 + i * .1, 900)
shot('04-recording'); print('host clock', round(time.time() - t0), 's, page clock', p.js('(Date.now()-__a)/1000'), 'button', p.js("document.getElementById('recT').textContent")); p.js("document.getElementById('recB').click()")
for _ in range(20):
    time.sleep(1); clip = p.js("__t.clip&&[__t.clip.b.size,__t.clip.b.type]")
    if clip: break
check('video made', bool(clip) and clip[0] > 30000, str(clip) + ' ' + str(p.js("document.getElementById('toast').textContent"))); shot('05-clip')
p.js("document.getElementById('vSave').click()"); time.sleep(5); print(p.js("document.getElementById('toast').textContent"))
ls = sh("ls -l '/sdcard/Movies/PDF Board/'"); print(ls); check('video in the gallery folder', '.mp4' in ls or '.webm' in ls)
adb('pull', '/sdcard/Movies/PDF Board/', OUT + '/video'); print('duration in the gallery (ms):', sh('content query --uri content://media/external/video/media --projection duration:mime_type:width:height'))
sh('input keyevent 4'); time.sleep(1.5); sh('input keyevent 4'); time.sleep(1.5); check('back leaves full screen', not p.js("document.body.classList.contains('full')")); shot('06-back')
p.js("document.getElementById('expB').click()"); time.sleep(6); print(p.js("document.getElementById('toast').textContent")); ls = sh("ls -l '/sdcard/Download/PDF Board/'"); print(ls); check('PDF saved in Downloads', '.pdf' in ls)
sh('input keyevent 4'); time.sleep(2); check('back goes to the file list', p.st()['home']); shot('07-files')
cards = p.js("document.querySelectorAll('#docs .card').length"); sh('am force-stop ' + ID); time.sleep(1); sh('am start -W -n ' + ACT); time.sleep(3); p = Page(); time.sleep(3)
check('still Persian after a restart, without asking', p.js("document.documentElement.dir==='rtl'&&document.getElementById('lang').hidden")); shot('08-restart')
check('files are kept after a restart', p.js("document.querySelectorAll('#docs .card').length") == cards and p.js("document.querySelectorAll('#recs .card').length") == 1)
log = sh('logcat -d'); check('no exception in the app', 'at io.github.a_mirnejad' not in log)
open(OUT + '/logcat.txt', 'w').write('\n'.join(l for l in log.splitlines() if re.search('pdfboard|chromium|AndroidRuntime', l))[-60000:])
print('FAILED: ' + ', '.join(failed) if failed else 'ALL PASSED'); sys.exit(bool(failed))
