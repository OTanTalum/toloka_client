import subprocess,json,sys,time,urllib.request,base64,os
eng,root,torrent=sys.argv[1:4]
exe=eng+'/runtime/bin/'+('javaw.exe' if os.name=='nt' else 'java')
lib=[f for f in os.listdir(eng+'/lib') if f.endswith(('.dll','.so'))][0]
p=subprocess.Popen([exe,'-Xmx256m','-XX:+UseSerialGC',f'-Dlibtorrent4j.jni.path={eng}/lib/{lib}','-cp',eng+'/lib/*','io.github.otantalum.toloka_client.MainKt',root],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
n=0
def call(m,**a):
    global n;n+=1
    p.stdin.write((json.dumps(dict(id=n,method=m,args=a))+'\n').encode());p.stdin.flush()
    r=json.loads(p.stdout.readline());assert r['id']==n
    if 'error' in r: print(m,r)
    return r.get('result')
print(call('stats'))
t=time.time()
if torrent.startswith('magnet:'): fs=call('open',magnet=torrent)
else: fs=call('open',torrent=base64.b64encode(open(torrent,'rb').read()).decode())
print(round(time.time()-t,1),fs)
subs=call('subtitles');print(subs)
f=max(fs,key=lambda f:f['size']);url=call('stream',index=f['index'],subtitles=[s['index'] for s in subs][:2]);print(url)
urllib.request.install_opener(urllib.request.build_opener(urllib.request.ProxyHandler({})))
def get(a,b):
    t=time.time();d=urllib.request.urlopen(urllib.request.Request(url,headers={'Range':f'bytes={a}-{b}'}),timeout=90).read();print('range',a,len(d),d[:4],round(time.time()-t,1),'s',flush=True);assert len(d)==b-a+1
get(0,1<<20);get(f['size']-100000,f['size']-1);time.sleep(3);get(f['size']//2,f['size']//2+(1<<20))
for i in range(5): time.sleep(1);print(call('stats'))
print('subs',[len(call('subtitle',index=s['index']) or '') for s in subs][:2])
x=urllib.request.urlopen(url); x.read(100)
p.stdin.close();t=time.time();print('exit',p.wait(40),round(time.time()-t,1),'s')
print('cache',[ (d,len(fl)) for d,_,fl in os.walk(root)])
