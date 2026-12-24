import asyncio,base64,threading,http.server,functools,sys
from playwright.async_api import async_playwright
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(s,*a):pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',8123),functools.partial(H,directory=sys.argv[2] if len(sys.argv)>2 else 'app'));threading.Thread(target=srv.serve_forever,daemon=True).start()
EV='''([type,pt,id,x,y])=>document.getElementById('stage').dispatchEvent(new PointerEvent(type,{pointerType:pt,pointerId:id,clientX:x,clientY:y,width:pt==='touch'?110:20,height:pt==='touch'?110:20,pressure:.5,bubbles:true,cancelable:true}))'''
kind=sys.argv[1] if len(sys.argv)>1 else 'chromium'
async def main():
  async with async_playwright() as p:
    if kind=='chromium': b=await p.chromium.launch(args=['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream']);cx=await b.new_context(viewport={'width':1180,'height':820},device_scale_factor=2,permissions=['microphone'])
    else: b=await p.webkit.launch();cx=await b.new_context(viewport={'width':1180,'height':820},device_scale_factor=2)
    g=await cx.new_page();g.on('pageerror',lambda e:print('ERR',e));g.on('console',lambda m:m.type=='error' and print('CON',m.text))
    ev=lambda *a:g.evaluate(EV,list(a)); st=lambda:g.evaluate('__t.s'); W=g.wait_for_timeout
    async def tap(x,y): await ev('pointerdown','touch',50,x,y);await ev('pointerup','touch',50,x,y)
    async def pen(x,y,n=20):
        await ev('pointerdown','pen',9,x,y)
        for i in range(n): await ev('pointermove','pen',9,x+i*8,y+(i%5)*6)
        await ev('pointerup','pen',9,x+n*8,y)
    async def pinch(f,cx_=590,cy=460):
        await ev('pointerdown','touch',1,cx_-80,cy);await ev('pointerdown','touch',2,cx_+80,cy)
        for i in range(1,11):
            d=80*(1+(f-1)*i/10);await ev('pointermove','touch',1,cx_-d,cy);await ev('pointermove','touch',2,cx_+d,cy);await W(16)
        await ev('pointerup','touch',1,cx_-80*f,cy);await ev('pointerup','touch',2,cx_+80*f,cy)
    shot=lambda n:g.screenshot(path=n+'.png')
    await g.goto('http://127.0.0.1:8123/');await W(1500);await shot('h0');print('start',await st())
    await g.set_input_files('#fileI','t.pdf');await W(1500);print('opened',await st(),await g.inner_text('#toast'))
    await g.click('[data-t=pen]');await pen(500,400);await pen(480,300)
    await W(1300);await pinch(2.5);await W(700);print('pinched ~2.5',await st());await shot('h1')
    await pen(600,500);print('stroke at zoom',await st());await W(600)
    await tap(1000,400);await W(100);print('turn keeps zoom',await st());await W(500)
    await tap(1000,400);await W(400);print('next',await st());await tap(100,400);await W(300);await tap(100,400);await W(400);print('back x2',await st());await shot('h2')
    await g.click('#zFit');await W(400);print('fit',await st());await shot('h3')
    await g.click('#zIn');await g.click('#zIn');print('+ +',await st());await g.click('#zFit')
    await g.click('#fullB');await W(300);print('full:',await g.evaluate('document.body.className'));await tap(560,400);await W(520);print('middle tap:',await g.evaluate('document.body.className'));await g.click('#fullB');print('left:',repr(await g.evaluate('document.body.className')))
    if kind!='chromium':await g.click('#micB')
    for n in range(3):
        if n==1:
            await g.click('#zIn');await g.click('#zIn');await g.click('#zIn')
        await g.click('#recB');await W(1500);print('rec',n,await st(),await g.inner_text('#recT'))
        await g.click('[data-t=laser]');await pen(500,350)
        if n==1:await W(900);await pinch(1.4);await W(500);await pinch(.3);await W(500);print('zoom in rec',await st())
        await g.click('#recB');await W(1500);print('stopped',await st(),await g.is_visible('#clip'),await g.inner_text('#vInfo'))
        r=await g.evaluate('''async()=>{const c=__t.clip;if(!c)return null;return[c.ext,await new Promise(r=>{const f=new FileReader();f.onload=()=>r(f.result.split(',')[1]);f.readAsDataURL(c.b)})]}''')
        if r:open(f'c{n}.{r[0]}','wb').write(base64.b64decode(r[1]))
    await W(500);await g.click('#recB');await W(600);print('4th starts with panel open',await st());await g.click('#recB');await W(900);await g.click('#vClose')
    await g.click('[data-t=laser]');await g.evaluate("const d=document.getElementById('dur');d.value=1;d.dispatchEvent(new Event('input',{bubbles:true}))");print('hold',await g.inner_text('#durO'));await pen(500,350);await W(100);await shot('h4');a=await st();await W(500);print('laser now/after .6s',a['laser'],(await st())['laser'])
    await g.click('#filesB');await W(900);await shot('h5');print('home',await st(),await g.evaluate("[document.querySelectorAll('#docs .card').length,document.querySelectorAll('#recs .card').length]"))
    await g.click('#docs .o');await W(700);print('reopen',await st())
    await g.reload();await W(1500);print('reload resumes',await st())
    await b.close()
asyncio.run(main())
