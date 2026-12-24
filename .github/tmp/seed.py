# Розріджений файл на SIZE ГБ із позначками на початку кожного МБ.
import libtorrent as lt,sys,os,time,threading,http.server,subprocess
T,gb=sys.argv[1],int(sys.argv[2]);os.makedirs(T+'/seed/show',exist_ok=True)
f=T+'/seed/show/Big.mkv';open(f,'wb').close()
if os.name=='nt': subprocess.run(['fsutil','sparse','setflag',f.replace('/','\\')],check=True)
with open(f,'r+b') as h:
    h.truncate(gb<<30)
    for m in range(0,gb*1024,1): h.seek(m<<20);h.write(b'%012d'%m)
fs=lt.file_storage();lt.add_files(fs,T+'/seed/show')
t=lt.create_torrent(fs,8<<20);t.add_tracker('http://127.0.0.1:7979/announce');t.set_priv(True);s0=time.time();lt.set_piece_hashes(t,T+'/seed');print('hashed',time.time()-s0,flush=True)
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        b=lt.bencode({b'interval':60,b'peers':bytes([127,0,0,1])+(6999).to_bytes(2,'big')});s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(*a):pass
threading.Thread(target=http.server.HTTPServer(('127.0.0.1',7979),H).serve_forever,daemon=True).start()
s=lt.session({'listen_interfaces':'127.0.0.1:6999','allow_multiple_connections_per_ip':True})
raw=lt.bencode(t.generate());p=lt.add_torrent_params();p.ti=lt.torrent_info(lt.bdecode(raw));p.save_path=T+'/seed';p.flags|=lt.torrent_flags.seed_mode
h=s.add_torrent(p);h.set_upload_limit(60<<20)
open(T+'/t.tmp','wb').write(raw);os.replace(T+'/t.tmp',T+'/big.torrent')
while 1: time.sleep(1)
