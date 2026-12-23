"""Installs Windows from an ISO in QEMU, runs guest.ps1 there and collects its log and screenshots.

Usage: run.py <windows.iso> <update.msu> <LiquidGlassSetup.exe> <output folder>
"""
import http.server, json, os, pathlib, shutil, socket, subprocess, sys, threading, time

iso, update, setup, out = map(pathlib.Path, sys.argv[1:5])
here = pathlib.Path(__file__).parent
work = pathlib.Path('vm-work'); work.mkdir(exist_ok=True); out.mkdir(exist_ok=True)
files = {'guest.ps1': here / 'guest.ps1', 'LiquidGlassSetup.exe': setup, 'update.msu': update}
done = threading.Event(); failed = threading.Event(); alive = threading.Event(); lock = threading.Lock()


def qmp(command, **arguments):
    with lock, socket.socket(socket.AF_UNIX) as s:
        s.connect(str(work / 'qmp')); f = s.makefile('rw')
        f.readline()
        for c in ({'execute': 'qmp_capabilities'}, {'execute': command, 'arguments': arguments}):
            f.write(json.dumps(c) + '\n'); f.flush()
            while 'event' in (r := json.loads(f.readline())): pass
        return r


def shot(name):
    ppm = (work / 'shot.ppm').absolute()
    qmp('screendump', filename=str(ppm)); time.sleep(1)
    subprocess.run(['convert', str(ppm), '-quality', '85', str(out / f'{name}.jpg')], check=False)


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def reply(self, body=b'ok'):
        self.send_response(200); self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        kind, _, name = self.path.strip('/').partition('/')
        if kind == 'shot': shot(os.path.basename(name)); self.reply()
        elif (f := files.get(name)) and f.exists():
            self.send_response(200); self.send_header('Content-Length', str(f.stat().st_size)); self.end_headers()
            with open(f, 'rb') as src: shutil.copyfileobj(src, self.wfile, 1 << 20)
        else: self.send_error(404)

    def do_POST(self):
        text = self.rfile.read(int(self.headers['Content-Length'])).decode('utf-8', 'replace')
        print(text, flush=True)
        with open(out / 'log.txt', 'a') as f: f.write(text + '\n')
        self.reply(); alive.set()
        if 'GUEST FAILED' in text: failed.set()
        if 'GUEST DONE' in text: done.set()


threading.Thread(target=http.server.ThreadingHTTPServer(('127.0.0.1', 8000), Handler).serve_forever, daemon=True).start()
cd = work / 'cd'; cd.mkdir(exist_ok=True); shutil.copy(here / 'Autounattend.xml', cd)
subprocess.run(['genisoimage', '-quiet', '-J', '-r', '-o', work / 'unattend.iso', cd], check=True)
subprocess.run(['qemu-img', 'create', '-q', '-f', 'qcow2', work / 'disk.qcow2', '64G'], check=True)
shutil.copy('/usr/share/OVMF/OVMF_VARS_4M.fd', work / 'vars.fd')
vm = subprocess.Popen([
    'qemu-system-x86_64', '-enable-kvm', '-machine', 'q35', '-cpu', 'host,hv_relaxed,hv_vapic,hv_spinlocks=0x1fff,hv_time',
    '-smp', '4', '-m', '10G', '-display', 'none', '-qmp', f'unix:{work}/qmp,server,nowait',
    '-drive', 'if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd',
    '-drive', f'if=pflash,format=raw,file={work}/vars.fd',
    '-drive', f'id=d0,if=none,format=qcow2,cache=unsafe,file={work}/disk.qcow2', '-device', 'ide-hd,drive=d0,bus=ide.0,bootindex=1',
    '-drive', f'id=c0,if=none,media=cdrom,file={iso}', '-device', 'ide-cd,drive=c0,bus=ide.1,bootindex=2',
    '-drive', f'id=c1,if=none,media=cdrom,file={work}/unattend.iso', '-device', 'ide-cd,drive=c1,bus=ide.2',
    '-device', 'VGA,edid=on,xres=1600,yres=900', '-device', 'qemu-xhci', '-device', 'usb-tablet',
    '-netdev', 'user,id=n0', '-device', 'e1000e,netdev=n0'])
start = time.time()
time.sleep(3)
for _ in range(20):   # "Press any key to boot from CD"
    qmp('send-key', keys=[{'type': 'qcode', 'data': 'ret'}]); time.sleep(1)
n = 0
# Windows must sign in within 40 minutes; the whole run may take two hours on a slow machine.
while not done.wait(120) and vm.poll() is None and time.time() - start < 60 * (120 if alive.is_set() else 40):
    n += 1; shot('progress')
    print(f'{int(time.time() - start) // 60} min', flush=True)
vm.kill(); vm.wait()   # the disk stays locked until it is gone
sys.exit(2 if failed.is_set() else 0 if done.is_set() else 1)
