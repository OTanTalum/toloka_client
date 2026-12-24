import os,subprocess,sys,time,pyautogui as g
g.FAILSAFE=False
out=os.environ['SHOTS']
def shot(n): g.screenshot().save(f'{out}/{n}.jpg',quality=85)
def ps(): 
    r=subprocess.run('tasklist',capture_output=True).stdout.decode(errors='replace'); return [l[:80] for l in r.splitlines() if 'toloka' in l or 'javaw' in l]
print(g.size())
real=subprocess.Popen([sys.argv[1]]);time.sleep(10);shot('1-real')
g.click(18+53,41+240);time.sleep(3);shot('1b-real-settings');g.click(18+53,41+112);time.sleep(1);g.write('dune');g.press('enter');time.sleep(6);shot('1c-real-search');print(ps())
g.hotkey('alt','f4');time.sleep(3);print('real exit',real.poll())
demo=subprocess.Popen([sys.argv[2]]);time.sleep(8);shot('2-demo')
second=subprocess.Popen([sys.argv[2]]);time.sleep(3);print('second instance exit',second.poll())
g.click(18+988,690);time.sleep(3);shot('3-title')
g.click(18+360,41+160);time.sleep(4);shot('3b-files');g.click(18+390,41+80)
for i in range(2): time.sleep(6);g.moveTo(600+i*5,400);time.sleep(.5);shot(f'4-play{i}')
g.press('f');time.sleep(3);g.moveTo(800,500);g.moveTo(805,505);time.sleep(.6);shot('5-full')
g.press('right',presses=6);time.sleep(10);g.moveTo(815,515);time.sleep(.5);shot('6-seek')
g.press('esc');time.sleep(2);shot('7-esc');print(ps())
g.hotkey('alt','f4');time.sleep(6);print('demo exit',demo.poll(),ps())
for v in('LOCALAPPDATA','APPDATA'):
    for d,_,f in os.walk(os.environ[v]+'/otantalum'): print(d,f)
demo=subprocess.Popen([sys.argv[2]]);time.sleep(6);shot('8-again')

g.hotkey('alt','f4');time.sleep(5)
setup=subprocess.run([sys.argv[3],'/S']);print('setup',setup.returncode)
inst=os.environ['LOCALAPPDATA']+'/Programs/toloka_client'
print(os.listdir(inst))
app=subprocess.Popen([inst+'/toloka_client.exe']);time.sleep(6);shot('9-installed')
r=subprocess.run([inst+'/uninstall.exe','/S']);time.sleep(8);print('uninstall while open',os.path.exists(inst+'/toloka_client.exe'))
g.hotkey('alt','f4');time.sleep(4)
r=subprocess.run([inst+'/uninstall.exe','/S']);time.sleep(8);print('left after uninstall',os.path.exists(inst))
