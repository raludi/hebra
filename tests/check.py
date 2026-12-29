"""Prueba de integración con un Markdown local, sin guardar notas ni resultados."""
import datetime as dt
import http.client
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tarfile
import tempfile
import zipfile

app = Path(__file__).resolve().parents[1] / 'dist/hebra'
sample = Path(sys.argv[1]).read_text(encoding='utf-8')
assert sample.strip(), 'Pasa una copia local de un Markdown con contenido.'


def cli(*args):
    return subprocess.check_output([app, *args], env=env, cwd=tmp, text=True, timeout=8)


def fetch(path, status=200, host='127.0.0.1:8943', method='GET'):
    c = http.client.HTTPConnection('127.0.0.1', 8943, timeout=5)
    c.request(method, path, headers={'Host': host})
    r = c.getresponse()
    content = r.read()
    c.close()
    assert r.status == status, (path, r.status, status)
    if status == 200 and path != '/':
        assert r.headers.get('Cache-Control') == 'no-store'
        return json.loads(content)
    return content


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp) / 'memoria local'
    env = dict(os.environ, HEBRA_HOME=str(root), HEBRA_NO_OPEN='1', PATH='/usr/bin:/bin')
    # Las dos descargas incluyen las mismas condiciones que el código fuente.
    with tarfile.open(app.parent / 'hebra-macos-arm64.tar.gz') as cli_pkg, \
            zipfile.ZipFile(app.parent / 'Hebra-macos-arm64.zip') as mac_pkg:
        info = plistlib.loads(mac_pkg.read('Hebra.app/Contents/Info.plist'))
        assert cli('--version').strip() == 'hebra ' + info['CFBundleShortVersionString']
        assert all(not f.extra and f.filename.startswith('Hebra.app/') for f in mac_pkg.infolist())
        assert all(f.isreg() and not f.pax_headers and f.uid == f.gid == 0 for f in cli_pkg.getmembers())
        for name in ('LICENSE', 'THIRD_PARTY_NOTICES'):
            original = (app.parents[1] / name).read_bytes()
            assert cli_pkg.extractfile(name).read() == original
            assert mac_pkg.read('Hebra.app/Contents/Resources/' + name) == original
        panel = mac_pkg.read('Hebra.app/Contents/Resources/panel.html')
        assert (app.parents[1] / 'macos/Lazo.svg').read_bytes() in panel
        assert b'id="openFile"' not in panel
        document = cli_pkg.extractfile('README.md').read()
        for image in ('assets/platform.svg', 'assets/follow-x.svg'):
            assert image.encode() in document and image in cli_pkg.getnames()
    # La guía de la descarga se abre también sin carpeta de memoria.
    rendered = subprocess.check_output([app, '--render-stdin'], env=env, input=document, timeout=8)
    assert rendered.startswith(b'<h1>Hebra</h1>') and not root.exists()
    assert b'https://x.com/rafael_lujan_' in rendered and b'&lt;div align' not in rendered
    assert subprocess.check_output([app, '--render-stdin'], env=env, input=b'', timeout=8) == b''
    invalid = subprocess.run([app, '--render-stdin'], env=env, input=b'\xff', capture_output=True, timeout=8)
    assert invalid.returncode != 0 and not invalid.stdout
    root.mkdir()
    guide = root / 'HEBRA.md'
    guide.write_text('conservar')
    cli('init', root)
    assert guide.read_text() == 'conservar'
    guide.unlink()
    instruction = cli('init', root)
    assert 'HEBRA.md' in instruction and 'cuando la tarea lo requiera' in instruction
    assert '--project' not in instruction and len(instruction.splitlines()) == 1
    assert guide.read_bytes() == (app.parents[1] / 'HEBRA.md').read_bytes()
    assert 'Sin resultados' in cli('inexistente')
    data = root / 'knowledge'
    raw = data / 'uno.md'
    raw.write_text('ÓRBITA hexágono\n' + sample + '\n' + 'é' * 4100)
    cli('init', root)
    for word in ('orbita', 'o\u0301rbita', 'HEXAGONO'):
        result = cli(word)
        assert 'knowledge/uno.md' in result and 'recortada' in result
        assert 'é' in result or len(sample) >= 3970
    assert raw.read_text().startswith('ÓRBITA')
    assert 'uno.md' in cli('hexágono')
    assert 'Sin resultados' in cli('hexagonoxyz')
    (data / 'prefijos.md').write_text('idénticoprefijoA idénticoprefijoB\n' + sample)
    assert 'prefijos.md' in cli('identicoprefijoa')
    assert 'Sin resultados' in cli('identicoprefijoc')
    for i in range(7):
        (data / f'corte-{i}.md').write_text('corteunico\n' + sample)
    result = cli('corteunico')
    assert result.count('knowledge/corte-') == 6 and result.count('corteunico\n') == 2
    (data / 'binario.md').write_bytes(b'\xff\x80')
    (data / 'incompleto.md').write_text('---\ntype: [\ntextoencontrable\n' + sample)
    assert 'incompleto.md' in cli('textoencontrable')
    (data / 'salto.md').symlink_to(Path(tmp) / 'fuera.md')
    (Path(tmp) / 'fuera.md').write_text('marcadorprivado\n' + sample)
    (root / 'atajo').symlink_to(tmp)
    (root / '.oculto.md').write_text('marcadorprivado')
    os.mkfifo(data / 'tubo.md')
    assert 'Sin resultados' in cli('marcadorprivado')
    (root / 'projects/project-local.md').write_text('---\ntype: project\n---\n' + sample)
    for days in (30, 31, 32):
        date = dt.date.today() - dt.timedelta(days=days)
        status = 'archived' if days == 32 else 'active'
        (data / f'd{days}.md').write_text(
            '---\r\ntype: decision\r\nproject: "[[project-local]]"\r\n'
            f'status: {status}\r\nlast_confirmed: {date}\r\n---\r\nmarca{days}\n' + sample)
    result = cli('--project', 'local')
    assert 'project-local.md' in result and 'd32.md' not in result
    assert 'd30.md' in result and 'd31.md' in result and result.count('por confirmar') == 1
    assert 'archivada' in cli('marca32')
    (data / 'sinfecha.md').write_text('---\ntype: decision\nlast_confirmed: x\n---\nsinfecha\n' + sample)
    assert 'por confirmar' in cli('sinfecha')
    server = subprocess.Popen([app, 'panel'], env=env, cwd=tmp,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        # El mensaje solo se emite después de enlazar el puerto.
        assert server.stdout.readline().startswith(b'Hebra'), 'Cierra el panel de prueba anterior.'
        assert fetch('/') == panel
        fetch('/', 403, host='invalid.test')
        fetch('/notes', 405, method='POST')
        fetch('/read?path=..%2Ffuera.md', 404)
        fetch('/read?path=knowledge%2Fsalto.md', 404)
        fetch('/read?path=atajo%2Ffuera.md', 404)
        fetch('/read?path=.oculto.md', 404)
        fetch('/read?path=HEBRA.md', 404)
        fetch('/notes?q=%ff', 400)
        catalog = fetch('/notes?catalog=1')
        assert 'todos' in catalog['folders'] and 'atajo' not in catalog['folders']
        nested = data / 'nivel nuevo' / 'detalle'
        nested.mkdir(parents=True)
        folder = nested.relative_to(root).as_posix()
        (nested / 'vacia').mkdir()
        (nested / '.privada').mkdir()
        tagged = nested / 'tags.md'
        tagged.write_text('---\ntags: [api, "pruebas", api, "#equipo/datos"]\n---\nmarcatags\n' + sample)
        found = fetch('/notes?q=marcatags&catalog=1')
        assert {folder, folder + '/vacia'} <= set(found['folders'])
        assert folder + '/.privada' not in found['folders']
        assert found['notes'][0]['tags'] == ['api', 'pruebas', 'equipo/datos']
        assert not found['notes'][0]['kind']
        tagged.write_text('---\r\ntype: nuevo\r\ntags:\r\n  - café\r\n  - "dos palabras"\r\n'
                          'otros:\r\n  - ignorar\r\n---\r\nmarcatags\n' + sample)
        updated = fetch('/notes?q=marcatags')[0]
        assert updated['tags'] == ['café', 'dos palabras'] and updated['kind'] == 'nuevo'
        assert fetch('/notes?q=orbita')[0]['tags'] == []
        tagged.unlink()
        (nested / 'vacia').rmdir()
        assert folder + '/vacia' not in fetch('/notes?catalog=1')['folders']
        assert not fetch('/notes?q=nuevamarca')
        assert fetch('/notes?q=nuevamarca&catalog=1&preview=1')['first'] is None
        assert 'Sin resultados' in cli('nuevamarca')
        extra = data / 'dos.md'
        extra.write_text('nuevamarca [[uno|alias]]\n\n<script>alert(1)</script>\n\n' + sample)
        assert 'dos.md' in cli('nuevamarca')
        assert fetch('/notes?q=nuevamarca')[0]['path'] == 'knowledge/dos.md'
        preview = fetch('/notes?q=nuevamarca&catalog=1&preview=1')
        assert preview['first'] == fetch('/read?path=knowledge%2Fdos.md&quick=1')
        assert fetch('/notes?q=nuevamarca&catalog=1')['first'] is None
        reading = fetch('/read?path=knowledge%2Funo.md')
        quick = fetch('/read?quick=1&path=knowledge%2Funo.md')
        assert quick['html'] == reading['html'] and not quick['incoming']
        assert 'knowledge/dos.md' in reading['incoming']
        assert fetch('/incoming?path=knowledge%2Funo.md') == reading['incoming']
        fetch('/incoming?path=knowledge%2Fsalto.md', 404)
        requests = ['/read?path=..%2Ffuera.md', '/read?path=knowledge%2Fsalto.md',
                    '/notes?q=%ff', '/otro', '/notes?q=nuevamarca&catalog=1&preview=1',
                    '/read?path=knowledge%2Funo.md&quick=1', '/incoming?path=knowledge%2Funo.md']
        stream = ('\n'.join(requests) + '\n').encode()
        lines = subprocess.check_output([app, '--window-stdio'], env=env, cwd=tmp,
                                        input=stream, timeout=8).splitlines()
        answers = [json.loads(line) for line in lines]
        assert answers[:4] == [None] * 4
        assert answers[4] == preview and preview['notes'] == fetch('/notes?q=nuevamarca')
        assert answers[5] == quick and answers[6] == reading['incoming']
        assert '<script>' not in fetch('/read?path=knowledge%2Fdos.md')['html']
        assert len(fetch('/notes?q=corteunico')) == 7
        extra.unlink()
        assert not fetch('/notes?q=nuevamarca')
    finally:
        if server.poll() is None:
            server.terminate()
        server.wait(timeout=5)
print('Correctas las pruebas de la CLI, la guía y el panel.')
