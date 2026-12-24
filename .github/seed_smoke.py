import libtorrent as lt,time,threading,http.server,urllib.parse,sys
import os,subprocess,imageio_ffmpeg
T=sys.argv[2];os.makedirs(T+'/seed/show',exist_ok=True)
open(T+'/seed/show/Demo.S01E01.uk.srt','w',encoding='utf-8').write('1\n00:00:01,000 --> 00:01:30,000\nПривіт із субтитрів\n')
for e,n in((1,'Серія S01E01'),(2,'Серія S01E02')):
    subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),*f'-loglevel error -y -f lavfi -i testsrc2=s=1280x720:r=24:d=120 -f lavfi -i sine=f=440:d=120 -c:v libx264 -preset ultrafast -b:v 6M -c:a aac'.split(),f'{T}/seed/show/{n}.mkv'],check=True)
fs=lt.file_storage();lt.add_files(fs,T+'/seed/show')
t=lt.create_torrent(fs,256*1024);t.add_tracker('http://127.0.0.1:7979/announce');t.set_priv(True);lt.set_piece_hashes(t,T+'/seed')
open(T+'/demo.torrent','wb').write(lt.bencode(t.generate()))
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        b=lt.bencode({b'interval':60,b'peers':bytes([127,0,0,1])+(6999).to_bytes(2,'big')});s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(*a):pass
threading.Thread(target=http.server.HTTPServer(('127.0.0.1',7979),H).serve_forever,daemon=True).start()
s=lt.session({'listen_interfaces':'127.0.0.1:6999','allow_multiple_connections_per_ip':True})
h=s.add_torrent({'ti':lt.torrent_info(T+'/demo.torrent'),'save_path':T+'/seed'})
h.set_upload_limit(int(sys.argv[1])*1024)
while 1: time.sleep(1)
