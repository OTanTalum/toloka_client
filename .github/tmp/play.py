import subprocess,json,sys,time,urllib.request,base64,os,shutil
name,eng,root,torrent=sys.argv[1:5]
print('=====',name,'free GB',round(shutil.disk_usage(os.path.dirname(root) or root).free/2**30,1),flush=True)
nt=os.name=='nt';exe=eng+'/runtime/bin/'+('javaw.exe' if nt else 'java')
p=subprocess.Popen([exe,'-Xmx256m','-XX:+UseSerialGC',f'-Dlibtorrent4j.jni.path={eng}/lib/libtorrent4j.'+('dll' if nt else 'so'),'-cp',eng+'/lib/*','io.github.otantalum.toloka_client.MainKt',root],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
n=0
def call(m,**a):
    global n;n+=1
    p.stdin.write((json.dumps(dict(id=n,method=m,args=a))+'\n').encode());p.stdin.flush()
    r=json.loads(p.stdout.readline())
    if 'error' in r: print(m,r)
    return r.get('result')
f=call('open',torrent=base64.b64encode(open(torrent,'rb').read()).decode())[0]
url=call('stream',index=f['index'],subtitles=[]);size=f['size']
op=urllib.request.build_opener(urllib.request.ProxyHandler({}))
def get(mb,count=2):
    t=time.time();a=mb<<20
    try:
        d=op.open(urllib.request.Request(url,headers={'Range':f'bytes={a}-{a+(count<<20)-1}'}),timeout=25).read()
        ok=len(d)==count<<20 and all(d[i<<20:(i<<20)+12]==b'%012d'%(mb+i) for i in range(count));print('MB',mb,'x',count,'ok' if ok else 'BAD',round(time.time()-t,1),'s',call('stats'),flush=True)
    except Exception as e: print('MB',mb,'FAIL',type(e).__name__,round(time.time()-t,1),'s',call('stats'),flush=True);return False
    return True
M=size>>20
if get(0) and get(M-2):
    get(M//2); get(100); get(M//4,1500)
p.stdin.close();print('exit',p.wait(60))
