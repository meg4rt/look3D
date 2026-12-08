"""Report every import and exit nonzero on an unexpected result or baseline drift."""
import argparse
import json
import math
import subprocess
import sys
from pathlib import Path


def compare(row, expected):
    if 'error' in expected:
        if row.get('error') != expected['error'] or row.get('exit') != 1:
            return f"expected importer error {expected['error']!r}"
        return None
    if 'error' in row:
        return row['error']
    for key in ('roots', 'nodes', 'meshes', 'triangles'):
        if key in expected and row[key] != expected[key]:
            return f"{key}: expected {expected[key]}, got {row[key]}"
    if 'dimensions' in expected:
        wanted, actual = expected['dimensions'], row['dimensions']
        if not isinstance(wanted, list) or len(wanted) != 3 or len(actual) != 3:
            return f'dimensions: expected three axes, baseline={wanted}, result={actual}'
        if not all(math.isclose(a, b, rel_tol=1e-5, abs_tol=1e-4) for a, b in zip(actual, wanted)):
            return f'dimensions: expected {wanted}, got {actual}'
    return None


def read_model(path, probe):
    result = subprocess.run([probe, path], capture_output=True, text=True, errors='replace')
    if result.returncode:
        return dict(exit=result.returncode, error=result.stderr.strip() or f'exit {result.returncode}')
    line = next((s for s in result.stdout.splitlines() if s.startswith('RESULT ')), '')
    fields = line.split()[1:]
    if len(fields) != 9:
        return dict(error='missing or incomplete probe result')
    try:
        stats = dict(zip(('roots', 'nodes', 'meshes', 'triangles'), map(int, fields[:4])))
        dimensions = list(map(float, fields[6:]))
        if not all(math.isfinite(v) and v >= 0 for v in dimensions) or stats['triangles'] <= 0:
            return dict(error='invalid geometry statistics')
        return dict(**stats, seconds=float(fields[4]), peakMiB=int(fields[5]), dimensions=dimensions)
    except ValueError as error:
        return dict(error=str(error))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('root', 'probe', 'output'):
        parser.add_argument(arg, type=Path)
    parser.add_argument('--baseline', type=Path, default=Path(__file__).with_name('sample-results.json'))
    parser.add_argument('--require-all', action='store_true', help='also fail on absent baseline files')
    args = parser.parse_args()
    if args.output.resolve() == args.baseline.resolve():
        parser.error('output must differ from the reference baseline')
    baseline = {r['file']: r for r in json.loads(args.baseline.read_text())}
    rows, failures = [], []
    for path in sorted(args.root.rglob('*')):
        if not path.is_file() or path.name.startswith('.') or path.suffix.lower() not in {'.stl', '.step', '.stp', '.3mf'}:
            continue
        name = str(path.relative_to(args.root))
        row = dict(file=name, **read_model(path, args.probe.resolve()))
        failure = compare(row, baseline.get(name, {}))
        if failure:
            row['mismatch'] = failure
            failures.append(f'{name}: {failure}')
        rows.append(row)
    if not rows:
        failures.append('no supported inputs found')
    if args.require_all:
        failures.extend(f'{name}: missing input' for name in sorted(baseline.keys() - {r['file'] for r in rows}))
    args.output.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + '\n')
    for failure in failures:
        print(failure, file=sys.stderr)
    print(f'{len(rows)} files, {len(failures)} mismatches')
    return int(bool(failures))


if __name__ == '__main__':
    sys.exit(main())
