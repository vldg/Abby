"""Compares the committed Abby spec with another copy, by operation and by schema.

Usage:
    python -I Tools/diff_spec.py [<new spec file or URL>] [<old spec file>]

The new copy defaults to https://api.abby.fr/api-docs/public.json (public, no
credentials), the old one to Spec/abby-public.json. It prints the versions,
then the operations added, removed or changed (parameters, body, responses,
deprecation) and the schemas added, removed or changed (properties, required
list, types). The exit code is 0 when nothing changed, 1 otherwise.

To adopt a new spec: save it over Spec/abby-public.json, run
Tools/Generator/generate.py, build and run the tests, and update the version
and date in CLAUDE.md.
"""
import json
import os
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAPSHOT = os.path.join(ROOT, 'Spec', 'abby-public.json')
LIVE = 'https://api.abby.fr/api-docs/public.json'
METHODS = ('get', 'post', 'put', 'patch', 'delete')


def load(source):
    if source.startswith('https://'):
        request = urllib.request.Request(source, headers={'User-Agent': 'abby-sdk-diff-spec'})
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.loads(response.read().decode('utf-8'))
    with open(source, encoding='utf-8') as handle:
        return json.load(handle)


def operations(spec):
    out = {}
    for path, item in spec.get('paths', {}).items():
        for method in METHODS:
            if method in item:
                out['%s %s' % (method.upper(), path)] = item[method]
    return out


def describe(node):
    """A compact, comparable form of a schema node."""
    return json.dumps(node, sort_keys=True, ensure_ascii=True)


def operation_changes(old, new):
    changes = []
    if bool(old.get('deprecated')) != bool(new.get('deprecated')):
        changes.append('deprecated: %s -> %s' % (bool(old.get('deprecated')), bool(new.get('deprecated'))))
    if old.get('operationId') != new.get('operationId'):
        changes.append('operationId: %s -> %s' % (old.get('operationId'), new.get('operationId')))
    params_old = {(p['in'], p['name']): p for p in old.get('parameters', [])}
    params_new = {(p['in'], p['name']): p for p in new.get('parameters', [])}
    for key in sorted(set(params_new) - set(params_old)):
        changes.append('parameter added: %s %s' % key)
    for key in sorted(set(params_old) - set(params_new)):
        changes.append('parameter removed: %s %s' % key)
    for key in sorted(set(params_old) & set(params_new)):
        a, b = params_old[key], params_new[key]
        if a.get('required') != b.get('required') or describe(a.get('schema')) != describe(b.get('schema')):
            changes.append('parameter changed: %s %s' % key)
    if describe(old.get('requestBody')) != describe(new.get('requestBody')):
        changes.append('request body changed')
    codes_old, codes_new = old.get('responses', {}), new.get('responses', {})
    for code in sorted(set(codes_new) | set(codes_old)):
        if code not in codes_old:
            changes.append('response %s added' % code)
        elif code not in codes_new:
            changes.append('response %s removed' % code)
        elif describe(codes_old[code].get('content')) != describe(codes_new[code].get('content')):
            changes.append('response %s changed' % code)
    return changes


def schema_changes(old, new):
    changes = []
    props_old, props_new = old.get('properties', {}), new.get('properties', {})
    for name in sorted(set(props_new) - set(props_old)):
        changes.append('property added: %s' % name)
    for name in sorted(set(props_old) - set(props_new)):
        changes.append('property removed: %s' % name)
    for name in sorted(set(props_old) & set(props_new)):
        a = {k: v for k, v in props_old[name].items() if k not in ('description', 'example')}
        b = {k: v for k, v in props_new[name].items() if k not in ('description', 'example')}
        if describe(a) != describe(b):
            changes.append('property changed: %s' % name)
    if sorted(old.get('required', [])) != sorted(new.get('required', [])):
        changes.append('required: %s -> %s' % (sorted(old.get('required', [])), sorted(new.get('required', []))))
    if describe(old.get('enum')) != describe(new.get('enum')):
        changes.append('enum values changed')
    return changes


def main(argv):
    new_source = argv[0] if argv else LIVE
    old_source = argv[1] if len(argv) > 1 else SNAPSHOT
    old, new = load(old_source), load(new_source)
    print('old: %s (%s)' % (old.get('info', {}).get('version'), old_source))
    print('new: %s (%s)' % (new.get('info', {}).get('version'), new_source))
    found = False
    ops_old, ops_new = operations(old), operations(new)
    for key in sorted(set(ops_new) - set(ops_old)):
        print('+ operation %s (%s)' % (key, ops_new[key].get('operationId')))
        found = True
    for key in sorted(set(ops_old) - set(ops_new)):
        print('- operation %s (%s)' % (key, ops_old[key].get('operationId')))
        found = True
    for key in sorted(set(ops_old) & set(ops_new)):
        for change in operation_changes(ops_old[key], ops_new[key]):
            print('~ operation %s: %s' % (key, change))
            found = True
    schemas_old = old.get('components', {}).get('schemas', {})
    schemas_new = new.get('components', {}).get('schemas', {})
    for name in sorted(set(schemas_new) - set(schemas_old)):
        print('+ schema %s' % name)
        found = True
    for name in sorted(set(schemas_old) - set(schemas_new)):
        print('- schema %s' % name)
        found = True
    for name in sorted(set(schemas_old) & set(schemas_new)):
        for change in schema_changes(schemas_old[name], schemas_new[name]):
            print('~ schema %s: %s' % (name, change))
            found = True
    if not found:
        print('No change in operations or schemas.')
    return 1 if found else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
