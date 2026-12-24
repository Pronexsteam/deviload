"""Packs Python for the app: see python.sh. usage: python -I python-pack.py <downloads> <android folder> <work folder>"""
import hashlib, pathlib, re, sys, zipfile

got, here, work = map(pathlib.Path, sys.argv[1:])
libs = here / 'app/src/main/jniLibs/arm64-v8a'
libs.mkdir(parents=True, exist_ok=True)
SHARED = {'libpython3.13.so', 'libssl_python.so', 'libcrypto_python.so'}
# What yt-dlp never needs: a console, a debugger, tests, the SQLite of browsers (cookies are not read here).
UNUSED = re.compile(r'^(config-3\.13|unittest|_pyrepl|sqlite3|idlelib|tkinter|test|turtle|ensurepip|venv|pydoc_data|lib2to3|curses|dbm|wsgiref)(/|\.|-)|^(pdb|doctest|pydoc|mailbox|_pyio|turtle|cProfile|profile|pstats|trace|_sysconfigdata__android_x86_64-linux-android)\.pyc$')
NATIVE = re.compile(r'^(_sqlite3|xx.*|_xx.*|_test.*|_interp.*|_lsprof|syslog|resource|termios)\.')
# The iPhone's extra files are made there; here a file's time is always the same, so that the same input gives the same zip.
TIME = (2026, 1, 1, 0, 0, 0)

files = {}
def safe(name): return not name.startswith('/') and '..' not in name.split('/') and not name.endswith('/')

with zipfile.ZipFile(got / 'arm64-v8a.zip') as box:
    for name in filter(safe, box.namelist()):
        base = name.rsplit('/', 1)[-1]
        if name.startswith('jniLibs/arm64-v8a/') and base in SHARED: (libs / base).write_bytes(box.read(name))
        elif name.startswith('lib-dynload/arm64-v8a/') and not NATIVE.match(base): files[f'lib/python3.13/lib-dynload/{base}'] = box.read(name)
        elif name.startswith('include/python3.13/'):
            target = work / name; target.parent.mkdir(parents=True, exist_ok=True); target.write_bytes(box.read(name))
with zipfile.ZipFile(got / 'stdlib-pyc.zip') as box:
    for name in filter(safe, box.namelist()):
        if not UNUSED.match(name): files[f'lib/python3.13/{name}'] = box.read(name)
for archive, folder in (('yt-dlp', 'yt_dlp/'), ('certifi.whl', 'certifi/')):
    with zipfile.ZipFile(got / archive) as box:
        for name in filter(safe, box.namelist()):
            if name.startswith(folder): files[f'app/{name}'] = box.read(name)
files['app/deviload_bridge.py'] = (here.parent / 'ios/Python/deviload_bridge.py').read_bytes().replace(b'\r\n', b'\n')
for needed in ('lib/python3.13/os.pyc', 'lib/python3.13/_android_support.pyc', 'lib/python3.13/encodings/__init__.pyc', 'app/yt_dlp/__init__.py', 'app/certifi/cacert.pem'):
    if needed not in files: raise SystemExit(f'{needed} is missing')

total = hashlib.sha256()
assets = here / 'app/src/main/assets'
with zipfile.ZipFile(assets / 'python.zip', 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as box:
    for name in sorted(files):
        total.update(name.encode() + b'\0' + files[name])
        box.writestr(zipfile.ZipInfo(name, TIME), files[name], zipfile.ZIP_DEFLATED, 9)
# The app unpacks the zip once for every new content, which this name stands for.
(assets / 'python.txt').write_text(total.hexdigest()[:16], encoding='ascii')
print(len(files), 'files,', sum(map(len, files.values())) >> 20, 'MB unpacked')
