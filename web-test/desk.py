"""The web app on a computer: mouse, keyboard, wheel, touchpad, pen buttons, full screen, saving.
   python3 desk.py [web folder] [chromium path]"""
import sys,threading,http.server,functools,os,tempfile
from playwright.sync_api import sync_playwright
HERE=os.path.dirname(os.path.abspath(__file__));WEB=sys.argv[1] if len(sys.argv)>1 else HERE+'/../web'
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(s,*a):pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=WEB));threading.Thread(target=srv.serve_forever,daemon=True).start()
U=f'http://127.0.0.1:{srv.server_port}/'
EV='''([t,k,id,x,y,b,bs])=>document.getElementById('stage').dispatchEvent(new PointerEvent(t,{pointerType:k,pointerId:id,clientX:x,clientY:y,width:20,height:20,pressure:.5,button:b,buttons:bs,bubbles:true,cancelable:true}))'''
WHEEL='''([l,gap])=>new Promise(r=>{let i=0;const f=()=>{if(i>=l.length)return r();document.getElementById('stage').dispatchEvent(new WheelEvent('wheel',{deltaY:l[i],wheelDeltaY:Math.abs(l[i])===100?l[i]*-1.2:l[i]*-3,clientX:600,clientY:400,bubbles:true,cancelable:true}));i++;setTimeout(f,gap)};f()})'''
WIN='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36'
bad=[]
def ok(n,c,x=''):
    print('ok ' if c else 'BAD',n,x)
    if not c:bad.append(n)
with sync_playwright() as p:
    a={'args':['--use-fake-ui-for-media-stream','--use-fake-device-for-media-stream']}
    if len(sys.argv)>2:a['executable_path']=sys.argv[2]
    b=p.chromium.launch(**a)
    def page(**k):
        c=b.new_context(viewport={'width':1366,'height':768},service_workers='block',**k);g=c.new_page();g.on('pageerror',lambda e:ok('no script error',False,str(e)))
        g.goto(U);g.wait_for_timeout(800);g.click('#helpB');g.wait_for_timeout(900);return g
    g=page(user_agent=WIN);st=lambda:g.evaluate('__t.s');W=g.wait_for_timeout;cl=lambda:g.evaluate('document.body.className').split();key=g.keyboard.press
    def at(i):W(120);return st()['cur']==i
    def home():key('Home');W(250)
    def drag(y,button='left',x=450):
        g.mouse.move(x,y);g.mouse.down(button=button);[g.mouse.move(x+i*8,y+i%3*3) for i in range(1,26)];g.mouse.up(button=button)
    ok('guide has a computer page',st()['n']==4,st());key('End');ok('End',at(3));g.screenshot(path=tempfile.gettempdir()+'/desk-guide.png');home();ok('Home',at(0))
    # wheel
    g.mouse.move(600,400);g.mouse.wheel(0,100);ok('one notch, one page',at(1));g.mouse.wheel(0,-100);ok('notch back',at(0));W(300)
    g.evaluate(WHEEL,[[100,100],70]);ok('two quick notches, two pages',at(2));W(300);home()
    g.evaluate(WHEEL,[[2,6,14,30,45,60,66,50,40,30,22,16,11,8,5,3,2,1,1],16]);ok('touchpad run with its tail, one page',at(1))
    g.evaluate(WHEEL,[[-4,-20,-40,-30,-20,-9],16]);ok('turning back at once',at(0));W(300)
    g.evaluate(WHEEL,[[1,2,3,2],16]);ok('a tiny touch of the touchpad does nothing',at(0));W(300)
    g.mouse.click(600,400,button='middle');ok('wheel click does nothing',at(0) and st()['st']==0)
    long=[3,10,25,50,80,120,150,140,120,100,90,80,70,60,50,45,40,35,30,26,22,18,15,12,10,8,7,6,5,4,3,2,2,1,1,1]
    g.evaluate(WHEEL,[long,16]);ok('strong touchpad swipe, one page',at(1));W(300);g.evaluate(WHEEL,[[120,140,160,150,100,80,60,40,20,10,5],16]);ok('touchpad swipe that starts at full speed, one page',at(2));W(300)
    home();g.evaluate(WHEEL,[[100,100,100],28]);W(500);ok('fast wheel, a page for every notch',at(3),st()['cur']);W(300);home()
    g.evaluate(WHEEL,[[5,20,40,60,40,-1,30,50,30,-2,20,60,10],16]);ok('uneven swipe, one page',at(1));W(300);home()
    # swipes one after another: fingers push, lift, the stream runs on by itself, and the next touch cuts it
    push=[4,12,25,40,55,60,52,40];run=[round(38*.95**i) for i in range(70)]
    for name,rest in[('quick',18),('calm',45)]:
        g.evaluate(WHEEL,[push+run[:rest]+push+run[:rest]+push+run,16]);ok(name+' swipes: three, three pages',at(3),st()['cur']);W(400);home()
    shaky=[4,30,12,60,20,70,15,55,40,8,44,36,10,30,34,6,28,24,5,20,18,4,14,12,3,9,8,2,5,4,1,2,1,1,1,1]
    g.evaluate(WHEEL,[shaky,16]);ok('one shaky swipe, one page',at(1),st()['cur']);W(400);home();g.evaluate(WHEEL,[shaky,33]);ok('the same, slower',at(1),st()['cur']);W(400);home()
    g.evaluate(WHEEL,[push+run,16]);ok('one swipe with its whole tail, one page',at(1),st()['cur']);W(400);home()
    g.evaluate(WHEEL,[[5,20,40,60,40,30,20,10,5,2,1],120]);ok('slow, thin stream, one page',at(1));W(300);home()
    g.click('#moreB');g.click('#swB');key('Escape');W(200);g.mouse.move(600,400);g.mouse.wheel(0,100);ok('switched off, wheel does nothing',at(0));g.click('#moreB');g.click('#swB');key('Escape');W(300)
    # keys
    for k,i in[('ArrowDown',1),('PageDown',2),('Space',3),('Shift+Space',2),('ArrowUp',1),('ArrowLeft',0)]:key(k);ok(k,at(i))
    for k,t in[('h','hl'),('l','laser'),('e','er'),('p','pen')]:key(k);ok('key '+k,st()['tool']==t)
    fa=lambda ch,code,ctrl:g.evaluate('([k,c,m])=>{dispatchEvent(new KeyboardEvent("keydown",{key:k,code:c,ctrlKey:m,bubbles:true,cancelable:true}))}',[ch,code,ctrl])
    fa('ث','KeyE',False);ok('Persian layout: eraser key',st()['tool']=='er');fa('ح','KeyP',False);ok('Persian layout: pen key',st()['tool']=='pen')
    g.click('[data-t=pen]');key('Space');ok('Space after a click on a tool turns the page',at(1));home()
    # mouse ink
    drag(300);drag(500);ok('mouse writes',st()['st']==2);key('Control+z');ok('Ctrl+Z',st()['st']==1);key('Control+y');ok('Ctrl+Y',st()['st']==2)
    fa('ظ','KeyZ',True);ok('Ctrl+Z on the Persian layout',st()['st']==1);key('Control+y')
    g.mouse.click(550,503,button='right');ok('right click or two-finger tap on ink erases nothing',st()['st']==2);drag(500,'right');ok('right button erases, tool stays',st()['st']==1 and st()['tool']=='pen',st());drag(500);ok('left writes again',st()['st']==2)
    g.mouse.move(450,600);g.mouse.down();g.mouse.move(500,600);g.mouse.wheel(0,100);ok('wheel while writing does nothing',at(0));g.mouse.up();ok('that stroke is kept',st()['st']==3);W(300)
    # pen: side button in the middle of a stroke
    n=st()['st'];g.evaluate(EV,['pointerdown','pen',9,450,200,0,1]);[g.evaluate(EV,['pointermove','pen',9,450+i*8,200,-1,1]) for i in range(1,12)]
    g.evaluate(EV,['pointermove','pen',9,538,200,2,3]);[g.evaluate(EV,['pointermove','pen',9,538,200+i*10,-1,3]) for i in range(1,12)]
    g.evaluate(EV,['pointermove','pen',9,538,320,2,1]);[g.evaluate(EV,['pointermove','pen',9,538+i*8,360,-1,1]) for i in range(1,12)];g.evaluate(EV,['pointerup','pen',9,626,360,0,0])
    ok('pen: writes, side button erases (two strokes on its way), let go writes',st()['st']==n+1-2+1,(n,st()['st']))
    n=st()['st'];g.evaluate(EV,['pointerdown','pen',9,450,680,5,32]);g.evaluate(EV,['pointermove','pen',9,480,680,-1,0]);g.evaluate(EV,['pointerup','pen',9,480,680,5,0]);ok('a pen that reports its eraser only at the start does not write',st()['st']==n)
    # zoomed
    key('Control+=');key('Control+=');W(300);ok('Ctrl and + zoom',st()['z']>1.5);c0=st()['cur'];key('ArrowDown');g.mouse.wheel(0,100);ok('zoomed: down and wheel move the page',at(c0));key('Control+0');ok('Ctrl+0',st()['z']==1);W(300)
    # full screen
    key('f');W(700);ok('F opens full screen',cl().count('full')==1 and g.evaluate('!!document.fullscreenElement'))
    g.mouse.move(600,400);g.mouse.move(600,2);W(100);ok('top edge shows the tools','peek' in cl());g.mouse.move(600,40);W(50);ok('they stay under the mouse','peek' in cl());g.mouse.move(600,500);W(50);ok('they go when it leaves','peek' not in cl())
    g.evaluate('document.exitFullscreen()');W(500);ok('browser leaves full screen, so does the app','full' not in cl());key('f');W(500);key('f');W(500);ok('F leaves it','full' not in cl() and not g.evaluate('!!document.fullscreenElement'))
    # recording
    key('f');W(500);key('r');W(2500);ok('R records in full screen',st()['rec']);g.mouse.move(600,2);W(100);g.click('#recB');W(2500);ok('stopped with the mouse from the top edge',not st()['rec'] and g.is_visible('#clip'));ok('save text',g.inner_text('#vSaveT')=='Save video' and not g.is_visible('#vHow'))
    key('r');W(300);ok('R does nothing over the finished video',not st()['rec'])
    toast=lambda:g.inner_text('#toast');shown=lambda:g.is_visible('#clip');n0=st()['st'];g.mouse.click(100,600);W(300);ok('a press outside closes it and writes nothing',not shown() and st()['st']==n0)
    recs=lambda:g.evaluate("document.querySelectorAll('#recs .card').length");key('Escape');W(500);g.click('#filesB');W(500);ok('closed without saving: stays in Recordings',recs()==1);g.click('#recs .o');W(300);ok('opens from there',shown())
    g.mouse.click(300,20);W(300);ok('press outside on the first screen only closes it',not shown() and st()['home'])
    g.click('#recs .o');W(200);g.evaluate("window.showSaveFilePicker=async()=>{throw new DOMException('no','AbortError')};0");g.click('#vSave');W(300);ok('cancelled save keeps the video',shown() and recs()==1 and 'cancelled' in toast())
    g.evaluate("window.wrote=0;window.showSaveFilePicker=async o=>{window.asked=o.suggestedName;return{createWritable:async()=>({write:async b=>{window.wrote=b.size},close:async()=>{}})}};0");g.click('#vSave');W(500);ok('saved: says so, closes, leaves Recordings',not shown() and recs()==0 and toast()=='Video saved.' and g.evaluate('wrote')>1000,g.evaluate('asked'));g.screenshot(path=tempfile.gettempdir()+'/desk-saved.png')
    g.click('#docs .o') if g.is_visible('#docs .o') else g.click('#helpB');W(700);key('r');W(1500);key('r');W(1500);g.click('#vDel');W(100);ok('Delete asks once',shown() and 'Delete?' in g.inner_text('#vDel'));g.screenshot(path=tempfile.gettempdir()+'/desk-clip.png');g.click('#vDel');W(400);g.click('#filesB');W(500);ok('deleted video is gone',not shown() and recs()==0)
    g.click('#helpB');W(600);key('r');W(1500);key('r');W(1500);g.evaluate('window.showSaveFilePicker=undefined;0')
    with g.expect_download() as d:g.click('#vSave')
    W(300);ok('browser without a save window: downloads, copy is kept',d.value.suggested_filename.endswith(('.mp4','.webm')) and not shown() and 'copy stays' in toast(),d.value.suggested_filename);g.click('#filesB');W(500);ok('that copy is in Recordings',recs()==1)
    # adding files: a real drop and a real paste of files
    pdf=os.path.join(HERE,'t.pdf');g=page(user_agent=WIN);st=lambda:g.evaluate('__t.s');docs=lambda:g.evaluate("document.querySelectorAll('#docs .card').length")
    cdp=g.context.new_cdp_session(g);data={'items':[],'files':[pdf],'dragOperationsMask':1}
    for t in('dragEnter','dragOver'):cdp.send('Input.dispatchDragEvent',{'type':t,'x':600,'y':400,'data':data})
    g.wait_for_timeout(80);ok('a hint while dragging','dropping' in g.evaluate('document.body.className'));g.screenshot(path=tempfile.gettempdir()+'/desk-drop.png')
    cdp.send('Input.dispatchDragEvent',{'type':'drop','x':600,'y':400,'data':data});g.wait_for_timeout(1500);ok('dropped PDF opens',st()['n']==5 and not st()['home'] and 'dropping' not in g.evaluate('document.body.className'),st())
    g.click('#filesB');g.wait_for_timeout(600);c0=docs()
    PASTE='''async([l])=>{const d=new DataTransfer();for(const[n,t]of l)d.items.add(new File([t==='application/pdf'?await(await fetch('/'+n).catch(()=>0))?.blob?.()||'':'x'],n,{type:t}));document.dispatchEvent(new ClipboardEvent('paste',{clipboardData:d,bubbles:true,cancelable:true}))}'''
    g.route('**/x.pdf',lambda r:r.fulfill(path=pdf,content_type='application/pdf'));g.route('**/y.pdf',lambda r:r.fulfill(path=pdf,content_type='application/pdf'))
    g.evaluate(PASTE,[[['x.pdf','application/pdf'],['y.pdf','application/pdf']]]);g.wait_for_timeout(2000);ok('two pasted PDFs, the last is open',g.inner_text('#docN')=='y' and st()['n']==5);g.click('#filesB');g.wait_for_timeout(600);ok('both are in the list',docs()==c0+2,(c0,docs()))
    g.evaluate(PASTE,[[['a.png','image/png']]]);g.wait_for_timeout(300);ok('a picture is refused with a message','Only PDF' in g.inner_text('#toast') and st()['home'])
    # a touch laptop
    g=page(user_agent=WIN,has_touch=True);g.evaluate("Object.defineProperty(navigator,'maxTouchPoints',{value:10});navigator.canShare=()=>true;navigator.share=async()=>{window.shared=1};0")
    g.click('#moreB')
    with g.expect_download() as d:g.click('#expB')
    ok('touch laptop: PDF downloads, no share panel',not g.evaluate('window.shared'));g.touchscreen.tap(1000,400);g.wait_for_timeout(200);ok('touch laptop: tap turns the page',g.evaluate('__t.s.cur')==1)
    # tablets keep their ways
    for n,ua in[('iPad','Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15'),('Android','Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36')]:
        c=b.new_context(viewport={'width':1180,'height':820},service_workers='block',has_touch=True,user_agent=ua);c.add_init_script("Object.defineProperty(navigator,'maxTouchPoints',{get:()=>5})");g=c.new_page();g.goto(U);g.wait_for_timeout(700);g.click('#helpB');g.wait_for_timeout(700)
        ok(n+' is not taken for a computer',not g.evaluate('DESK') and g.evaluate('__t.s.n')==3 and 'Save to' in g.evaluate("document.getElementById('vSaveT').textContent"))
    b.close()
print('FAILED: '+', '.join(bad) if bad else 'ALL PASSED');sys.exit(bool(bad))
