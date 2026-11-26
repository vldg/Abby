"""Generates the model and resource units of the Abby SDK.

Usage: python -I Tools/Generator/generate.py [--check] [--out <folder>]

Reads Spec/abby-public.json, Tools/Generator/config.json and the Pascal
snippets of Tools/Generator/extras, and writes into Source/:

    Abby.Models.Common.pas    records and constants several groups share
    Abby.Models.<Group>.pas   one per group: records, pages, inputs, constants
    Abby.Api.<Group>.pas      one per group: the resource class
    Abby.Api.pas              TAbbyApi, which owns every resource class

and Test/Test.Abby.Generated.pas, which calls every operation on the
simulated transport with a payload built from its schema.

With --check, nothing is written: the exit code says whether the files on
disk match what would be generated. With --out, the units go to another
folder (the test unit too), for a look before replacing Source/.

A generated unit starts with the HEADER line of pascal_writer.py. Only such
units are ever deleted, when the generator no longer produces them.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from naming import fail                      # noqa: E402
from spec_reader import Model                # noqa: E402
from pascal_writer import Writer, Extras, HEADER  # noqa: E402
from test_writer import TestWriter           # noqa: E402
from packages import write_packages          # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
SPEC = os.path.join(ROOT, 'Spec', 'abby-public.json')
CONFIG = os.path.join(HERE, 'config.json')
EXTRAS = os.path.join(HERE, 'extras')
SOURCE = os.path.join(ROOT, 'Source')
TEST = os.path.join(ROOT, 'Test')
TEST_UNIT = 'Test.Abby.Generated.pas'
LF = chr(10)
CRLF = chr(13) + chr(10)


def check_ascii(name, text):
    for number, line in enumerate(text.splitlines(), 1):
        if any(ord(c) > 127 for c in line):
            fail('%s:%d is not ASCII: %r' % (name, number, line))


def main(argv):
    check = '--check' in argv
    out = None
    if '--out' in argv:
        out = os.path.abspath(argv[argv.index('--out') + 1])
    with open(SPEC, encoding='utf-8') as handle:
        spec = json.load(handle)
    with open(CONFIG, encoding='utf-8') as handle:
        config = json.load(handle)
    model = Model(spec, config).build()
    extras = Extras(EXTRAS)
    files = Writer(model, extras).write_all()
    tests = TestWriter(model, config).text()
    unknown = set(extras.parts) - extras.used
    if unknown:
        fail('extras that match no unit or type: %s' % ', '.join(sorted(unknown)))
    targets = {}
    for name, text in files.items():
        targets[os.path.join(out or SOURCE, name)] = text
    if tests:
        targets[os.path.join(out or TEST, TEST_UNIT)] = tests
    # The packages list every unit of Source/: the hand-written ones on disk
    # (not those carrying the generated header) and the generated ones.
    units = {name[:-4] for name in files}
    for entry in os.listdir(SOURCE):
        if entry.endswith('.pas'):
            with open(os.path.join(SOURCE, entry), encoding='ascii', errors='replace') as handle:
                if handle.read(len(HEADER)) != HEADER:
                    units.add(entry[:-4])
    for path, text in write_packages(out or ROOT, units).items():
        targets[path] = text
    for path, text in targets.items():
        check_ascii(os.path.basename(path), text)
    # Generated units the generator no longer produces.
    stale = []
    folder = out or SOURCE
    for entry in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
        path = os.path.join(folder, entry)
        if entry.endswith('.pas') and path not in targets:
            with open(path, encoding='ascii', errors='replace') as handle:
                if handle.read(len(HEADER)) == HEADER:
                    stale.append(path)
    if check:
        differ = []
        for path, text in targets.items():
            current = None
            if os.path.exists(path):
                with open(path, encoding='ascii', newline='') as handle:
                    current = handle.read().replace('\r\n', '\n')
            if current != text.replace(CRLF, LF):
                differ.append(os.path.relpath(path, ROOT))
        differ += [os.path.relpath(p, ROOT) + ' (stale)' for p in stale]
        if differ:
            print('generate.py --check: these files differ from what would be generated:')
            for name in differ:
                print('  ' + name)
            return 1
        print('generate.py --check: %d files up to date' % len(targets))
        return 0
    if out:
        os.makedirs(out, exist_ok=True)
    for path, text in targets.items():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='ascii', newline='\n') as handle:
            handle.write(text)
    for path in stale:
        os.remove(path)
    print('generate.py: %d files written (%d operations, %d records), %d stale removed' % (
        len(targets), len(model.operations), len(model.records), len(stale)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
