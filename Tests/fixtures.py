"""Generate small, redistributable geometric fixtures and check the native importer."""
from pathlib import Path
import math
import struct
import re
import subprocess
import tempfile
import zipfile

CORE = 'http://schemas.microsoft.com/3dmanufacturing/core/2015/02'
REL = 'http://schemas.openxmlformats.org/package/2006/relationships'
MODEL = 'http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel'

def package(path, model):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>')
        z.writestr('_rels/.rels', f'<Relationships xmlns="{REL}"><Relationship Target="/3D/3dmodel.model" Id="r1" Type="{MODEL}"/></Relationships>')
        z.writestr('3D/3dmodel.model', model)

model = f'''<model xmlns="{CORE}" unit="inch" xml:lang="en-US"><resources>
<object id="1" type="model"><mesh><vertices><vertex x="0" y="0" z="0"/><vertex x="2" y="0" z="0"/><vertex x="0" y="1" z="0"/></vertices><triangles><triangle v1="0" v2="1" v3="2"/></triangles></mesh></object>
<object id="2" type="model"><components><component objectid="1" transform="0 1 0 -1 0 0 0 0 1 1 0 0"/></components></object>
</resources><build><item objectid="2"/><item objectid="2" transform="1 0 0 0 1 0 0 0 1 2 0 0"/></build></model>'''

def run(path, success):
    r = subprocess.run(['.build/probe',path],capture_output=True,text=True)
    assert (r.returncode == 0) == success, (path.name,r.stdout,r.stderr)
    return r.stdout.split('RESULT ')[-1].split()

with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    p=root/'nested.3mf'; package(p,model); values=run(p, True)
    assert values[:4]==['2','4','1','2'] and list(map(float,values[-3:])) == [76.2,50.8,0], values
    p=root/'ascii.stl'; p.write_text('solid wedge\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 2 0 0\nvertex 0 1 0\nendloop\nendfacet\nendsolid wedge\n'); assert run(p,True)[-3:]==['2','1','0']
    p=root/'broken.3mf';p.write_bytes(b'broken');run(p,False)
    p=root/'missing.3mf';package(p,model.replace('<component objectid="1"','<component objectid="7"'));run(p,False)
    p=root/'unknown.3mf';package(p,model.replace('unit="inch"','unit="inch" xmlns:new="urn:unknown" requiredextensions="new"'));run(p,False)
    p=root/'truncated.stl';p.write_bytes(bytes(80)+bytes([2,0,0,0])+bytes(50));run(p,False)
box=Path('Tests/Fixtures/box.step')
assert run(box,True)[-3:]==['2','3','4']
subprocess.run(['.build/probe',box,'--check-box'],check=True,capture_output=True)
with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    far = root/'offset.step'
    # Move 3D points only. STEP also contains 2D curve parameter coordinates.
    pattern = r"(CARTESIAN_POINT\('',\()([-\d.]+)(,[-\d.]+,[-\d.]+\)\))"
    far.write_text(re.sub(pattern, lambda m: m[1] + str(float(m[2]) + 100_000_000) + m[3], box.read_text()))
    assert run(far, True)[-3:] == ['2','3','4']
    rotated = root/'rotated.3mf'
    c = math.sqrt(0.5)
    package(rotated, model.replace('unit="inch"', 'unit="millimeter"')
            .replace('0 1 0 -1 0 0 0 0 1 1 0 0', f'{c} {c} 0 {-c} {c} 0 0 0 1 0 0 0')
            .replace('<item objectid="2" transform="1 0 0 0 1 0 0 0 1 2 0 0"/>', ''))
    sizes = list(map(float, run(rotated, True)[-3:]))
    assert all(math.isclose(a,b,abs_tol=1e-5) for a,b in zip(sizes,[3*c,2*c,0]))
    for path, size in [(root/'large.step', (32 << 20)+1), (root/'large.stl', 84+50*1_000_001)]:
        with path.open('wb') as stream:
            if path.suffix == '.stl':
                stream.write(bytes(80) + (1_000_001).to_bytes(4, 'little'))
            stream.truncate(size)
        preview = subprocess.run(['.build/probe',path,'--preview'], capture_output=True, text=True)
        assert preview.returncode == 1 and '超出交互预览预算' in preview.stderr, path
    preview = subprocess.check_output(['.build/probe',box,'--preview'], text=True)
    assert preview.split()[-3:] == ['2','3','4']
with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    binary = root / 'triangle.stl'
    blocks = []
    for edge in (1, 2):
        block = b'solid binary'.ljust(80, b' ') + struct.pack(
            '<I12fH', 1, 0, 0, 0, 0, 0, 0, edge, 0, 0, 0, edge, 0, 0)
        blocks.append(block)
        binary.write_bytes(block)
        assert run(binary, True)[-3:] == [str(edge), str(edge), '0']
    binary.write_bytes(b''.join(blocks))
    assert run(binary, True)[:4] == ['2', '2', '2', '2']
    binary.write_bytes(blocks[0] + blocks[1][:-1])
    run(binary, False)

    ascii_file = root / 'two-solids.stl'
    solid = ('solid part\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\n'
             'vertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\nendsolid part\n')
    ascii_file.write_text(solid * 2)
    assert run(ascii_file, True)[:4] == ['2', '2', '2', '2']
    for incomplete in (solid.split('vertex 1')[0], solid.split('endfacet')[0], solid.split('endsolid')[0]):
        ascii_file.write_text(solid + incomplete)
        run(ascii_file, False)

    # One shared mesh fits easily; 1001 instances of 1000 triangles exceed the draw budget.
    repeated = model.replace('<triangle v1="0" v2="1" v3="2"/>', '<triangle v1="0" v2="1" v3="2"/>' * 1000)
    repeated = re.sub(r'<build>.*?</build>', '<build>' + '<item objectid="1"/>' * 1001 + '</build>', repeated)
    assembly = root / 'instances.3mf'
    package(assembly, repeated)
    assert run(assembly, True)[:4] == ['1001', '1001', '1', '1001000']
    preview = subprocess.run(['.build/probe', assembly, '--preview'], capture_output=True, text=True)
    assert preview.returncode == 1 and '超出交互预览预算' in preview.stderr
print('PASS: geometry, malformed inputs and preview budgets')
