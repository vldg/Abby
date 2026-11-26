"""Writes Test/Test.Abby.Generated.pas: one test per operation.

Each test plans, on the simulated transport, a response built from the
operation's response record (the property examples where they fit the
field's kind, a typed placeholder elsewhere), calls the generated method
with sample arguments (the required fields of each body filled in), and
checks:

  - the method and the path of the one request sent;
  - the required query arguments it carries;
  - that the body holds only members its schema declares (the API rejects
    any other), or that there is no body at all;
  - that the response was read: Json assigned, one item in an array, the
    bytes of a download written to the stream.
"""
import json
import re

from naming import bare, pascal_string, pascal_literal
from spec_reader import (STRING, BOOLEAN, INT64, INTEGER, CENTS, DECIMAL, UNIX, ISO, DATE, ANYTIME, JSON,
                         RECORD, STRINGS, RECORDS)
from pascal_writer import HEADER, models_unit

SAMPLE_UNIX = 1767225600          # 2026-01-01T00:00:00Z
SAMPLE_ISO = '2026-01-02T03:04:05.000Z'
SAMPLE_DATE = '2026-01-02'


class TestWriter:
    def __init__(self, model, config):
        self.model = model
        self.config = config
        self.samples = {}        # function name -> lines
        self.sample_order = []
        self.payloads = {}       # record name -> function name

    # ------------------------------------------------------------------
    # Payloads
    # ------------------------------------------------------------------

    def value(self, field, stack):
        kind = field.kind
        example = field.example
        enum = field.type.enum
        if kind == STRING:
            if enum is not None and enum.values:
                return enum.values[0]
            return example if isinstance(example, str) else 'x'
        if kind == BOOLEAN:
            return True
        if kind == INTEGER:
            if enum is not None and enum.values:
                return int(enum.values[0]) if enum.numeric else enum.values[0]
            return example if isinstance(example, int) and not isinstance(example, bool) else 1
        if kind in (INT64, CENTS):
            if isinstance(example, int) and not isinstance(example, bool):
                return example
            return 100 if kind == CENTS else 1
        if kind == DECIMAL:
            if isinstance(example, (int, float)) and not isinstance(example, bool):
                return example
            return 1.5
        if kind in (UNIX, ANYTIME):
            if isinstance(example, int) and not isinstance(example, bool) and example > 0:
                return example
            return SAMPLE_UNIX
        if kind == ISO:
            return SAMPLE_ISO
        if kind == DATE:
            return SAMPLE_DATE
        if kind == JSON:
            return None if field.recursive else {}
        if kind == STRINGS:
            if enum is not None and enum.values:
                return [enum.values[0]]
            return ['x']
        record = field.type.record
        if record.name in stack or len(stack) > 8:
            return None if kind == RECORD else []
        item = self.payload_object(record, stack + [record.name])
        return item if kind == RECORD else [item]

    def payload_object(self, record, stack):
        return {f.json: self.value(f, stack) for f in record.fields.values()}

    def payload_function(self, record):
        name = 'Payload' + record.name
        if record.name not in self.payloads:
            self.payloads[record.name] = name
        return name

    def payload_text(self, record):
        return json.dumps(self.payload_object(record, [record.name]), separators=(',', ':'), ensure_ascii=True)

    # ------------------------------------------------------------------
    # Samples
    # ------------------------------------------------------------------

    def sample_expr(self, field):
        kind = field.kind
        enum = field.type.enum
        if kind == STRING:
            value = enum.values[0] if enum is not None and enum.values else 'x'
            return pascal_string(value)
        if kind == BOOLEAN:
            return 'True'
        if kind in (INT64, INTEGER):
            if enum is not None and enum.numeric and enum.values:
                return enum.values[0]
            return '1'
        if kind == CENTS:
            return '100'
        if kind == DECIMAL:
            return 'TAbbyDecimal.FromInt64(1)'
        if kind in (UNIX, ISO, DATE, ANYTIME):
            return 'EncodeDate(2026, 1, 2)'
        if kind == JSON:
            return 'TAbbyJson.NewObject'
        if kind == STRINGS:
            value = enum.values[0] if enum is not None and enum.values else 'x'
            return 'AbbyStrings([%s])' % pascal_string(value)
        record = field.type.record
        if kind == RECORD:
            return self.sample_function(record)
        return self.sample_array(record)

    def sample_function(self, record, body=None):
        if body is None and record.bodies:
            body = record.bodies[0]
        suffix = ''
        if record.role == 'input' and len(record.bodies) > 1:
            suffix = re.sub(r'^To(.*)Json$', r'\1', body.method)
        name = 'Sample' + record.name + suffix
        if name in self.samples:
            return name
        self.samples[name] = None           # a placeholder against recursion
        lines = ['function %s: %s;' % (name, record.type_name), 'begin']
        # Every field the body accepts, so that each writer runs once.
        if record.role == 'input':
            lines.append('  Result := %s.Empty;' % record.type_name)
            fields = [record.fields[j] for j in record.fields if j in body.fields]
        else:
            lines.append('  Result := Default(%s);' % record.type_name)
            fields = list(record.fields.values())
        for field in fields:
            if field.has:
                lines.append('  Result.Has%s := True;' % bare(field.name))
            lines.append('  Result.%s := %s;' % (field.name, self.sample_expr(field)))
        lines.append('end;')
        self.samples[name] = lines
        self.sample_order.append(name)
        return name

    def sample_array(self, record, body=None):
        item = self.sample_function(record, body)
        name = item + 'Array'
        if name in self.samples:
            return name
        self.samples[name] = ['function %s: %s;' % (name, record.array_name), 'begin', '  Result := nil;',
                              '  SetLength(Result, 1);', '  Result[0] := %s;' % item, 'end;']
        self.sample_order.append(name)
        return name

    # ------------------------------------------------------------------
    # Tests
    # ------------------------------------------------------------------

    def path_sample(self, op):
        values = {}
        path = op.path
        for index, param in enumerate(op.path_params, 1):
            values[param.json] = 'id-%d' % index
            path = path.replace('{%s}' % param.json, values[param.json])
        return path, values

    def query_sample(self, param):
        return {BOOLEAN: 'True', INT64: '1', STRINGS: 'nil'}.get(param.kind, "'x'")

    def test_method(self, op):
        api = 'FApi.%s.%s' % (op.group, op.name)
        path, values = self.path_sample(op)
        args = [pascal_string(values[p.json]) for p in op.path_params]
        local = []
        pre, post = [], []
        kind = op.response[0] if op.response else None
        if kind == 'binary':
            local.append('LStream: TMemoryStream;')
            args.append('LStream')
        expected_query = []
        for p in op.query_args:
            if p.required:
                args.append(self.query_sample(p))
                if p.kind == BOOLEAN:
                    expected_query.append('%s=true' % p.json)
                elif p.kind == STRING:
                    expected_query.append('%s=x' % p.json)
        body_keys = None
        if op.body:
            bkind, target = op.body[0], op.body[1]
            if bkind == 'input':
                args.append(self.sample_function(target, op.body[2]))
                body_keys = op.body[2].fields
            elif bkind == 'array':
                schema = self.model.ref_name(self.model.json_content(op.spec['requestBody'])['schema']['items'])
                body = next((b for b in target.bodies if b.schema == schema), target.bodies[0])
                args.append(self.sample_array(target, body))
                body_keys = body.fields
            else:
                args.append(self.sample_expr(target))
                body_keys = [target.json]
        if op.page_query:
            args.append('TAbbyPageQuery.Make(1, 10)')
            expected_query += ['page=1', 'limit=10']
        call = '%s(%s)' % (api, ', '.join(args)) if args else api
        url = 'Url(%s) + \'*\'' % pascal_string(path)
        lines = []
        if kind == 'record':
            record = op.response[1]
            local.append('LResult: %s;' % record.type_name)
            pre.append("FSimulated.Plan(%s, %s, %d, %s);" % (pascal_string(op.method), url, op.status,
                                                            self.payload_function(record)))
            post.append('LResult := %s;' % call)
            post.append("CheckTrue(Assigned(LResult.Json), 'The response is read');")
        elif kind == 'array':
            record = op.response[1]
            local.append('LResult: %s;' % record.array_name)
            pre.append("FSimulated.Plan(%s, %s, %d, '[' + %s + ']');" % (
                pascal_string(op.method), url, op.status, self.payload_function(record)))
            post.append('LResult := %s;' % call)
            post.append("CheckEquals(1, Length(LResult), 'One item read');")
        elif kind == 'binary':
            pre.append("FSimulated.PlanBytes(%s, %s, %d, BytesOf([1, 2, 3]), AbbyHeaders(['Content-Disposition', "
                       "'attachment; filename=\"file.bin\"']));" % (pascal_string(op.method), url, op.status))
            post.append('LStream := TMemoryStream.Create;')
            post.append('try')
            post.append("  CheckEquals('file.bin', %s);" % call)
            post.append("  CheckEquals(Int64(3), Int64(LStream.Size), 'The bytes are written');")
            post.append('finally')
            post.append('  LStream.Free;')
            post.append('end;')
        else:
            pre.append("FSimulated.Plan(%s, %s, %d, '');" % (pascal_string(op.method), url, op.status))
            post.append('%s;' % call)
        checks = ["CheckRequest(%s, %s);" % (pascal_string(op.method), pascal_string(path))]
        for q in expected_query:
            checks.append("CheckQuery(%s);" % pascal_string(q))
        if body_keys is not None:
            checks.append("CheckBodyKeys(%s);" % pascal_literal(',' + ','.join(body_keys) + ',', '    ', 80))
        else:
            checks.append('CheckNoBody(0);')
        name = 'Test' + op.name
        head = ['procedure TestGenerated%s.%s;' % (op.group, name)]
        if local:
            head.append('var')
            head += ['  ' + l for l in local]
        body = ['begin'] + ['  ' + l for l in pre + post + checks] + ['end;']
        return name, head + [wrap_long(l) for l in body]

    def text(self):
        groups = []
        for group in self.model.groups:
            ops = [op for op in self.model.operations if op.group == group and not op.custom]
            if ops and group not in groups:
                groups.append(group)
        tests = {}
        for group in groups:
            tests[group] = [self.test_method(op) for op in self.model.operations
                            if op.group == group and not op.custom]
        units = sorted({models_unit(r.group) for r in self.model.records.values()})
        lines = [HEADER.rstrip('\n'), 'unit Test.Abby.Generated;', '', '{',
                 '  One test per operation of the generated code, on the simulated', '  transport: the request it sends,',
                 '  and the response record reading a payload built from the schema.', '}', '',
                 '{$I Abby.inc}', '', 'interface', '', 'uses', '  SysUtils, Classes,', '  {$IFDEF FPC}',
                 '  fpcunit, testregistry,', '  {$ELSE}', '  TestFramework,', '  {$ENDIF}',
                 '  Test.Abby.ApiCase;', '', 'type',
                 '  /// <summary>The checks every generated test makes.</summary>',
                 '  TGeneratedCase = class(TApiTestCase)', '  protected',
                 '    /// <summary>The one request sent: its method, and its path before any query.</summary>',
                 '    procedure CheckRequest(const AMethod, APath: string);',
                 '    /// <summary>The query of the request holds the "name=value" AParam.</summary>',
                 '    procedure CheckQuery(const AParam: string);',
                 '    /// <summary>Every member of the body (or of each item) is one of AKeys, ",a,b,".</summary>',
                 '    procedure CheckBodyKeys(const AKeys: string);', '  end;', '']
        for group in groups:
            lines.append('  TestGenerated%s = class(TGeneratedCase)' % group)
            lines.append('  published')
            for name, _ in tests[group]:
                lines.append('    procedure %s;' % name)
            lines.append('  end;')
            lines.append('')
        lines += ['implementation', '', 'uses']
        uses = ['Abby.Types', 'Abby.Json', 'Abby.Http', 'Abby.Http.Simulated', 'Abby.Query', 'Abby.Models.Base'] + \
            units + ['Test.Abby.Support']
        lines += wrap_list(uses)
        lines.append('')
        body = []
        for group in groups:
            for _, method in tests[group]:
                body += method + ['']
        payloads = []
        for record_name, function in self.payloads.items():
            record = self.model.records[record_name]
            payloads += ['function %s: string;' % function, 'begin',
                         '  Result := ' + pascal_literal(self.payload_text(record), '    ') + ';', 'end;', '']
        samples = []
        for name in self.sample_order:
            samples += self.samples[name] + ['']
        lines += payloads + samples
        lines += [
            '{ TGeneratedCase }', '',
            'procedure TGeneratedCase.CheckRequest(const AMethod, APath: string);',
            'var', '  LUrl, LExpected: string;', 'begin',
            "  CheckEquals(1, RequestCount, 'One request');",
            '  CheckEquals(AMethod, Request(0).Method);',
            '  LUrl := Request(0).URL;',
            '  LExpected := Url(APath);',
            "  CheckEquals(LExpected, Copy(LUrl, 1, Length(LExpected)), 'Path');",
            "  CheckTrue((Length(LUrl) = Length(LExpected)) or (LUrl[Length(LExpected) + 1] = '?'), LUrl);",
            'end;', '',
            'procedure TGeneratedCase.CheckQuery(const AParam: string);',
            'var', '  LUrl: string;', 'begin',
            '  LUrl := Request(0).URL;',
            "  CheckTrue(TextContains(LUrl, '?' + AParam) or TextContains(LUrl, '&' + AParam), LUrl);",
            'end;', '',
            'procedure TGeneratedCase.CheckBodyKeys(const AKeys: string);',
            '',
            '  procedure CheckObject(const AObject: IAbbyJson);',
            '  var', '    I: Integer;', '  begin',
            "    CheckTrue(AObject.IsObject, 'An object');",
            '    for I := 0 to AObject.Count - 1 do',
            "      CheckTrue(Pos(',' + AObject.Name(I) + ',', AKeys) > 0, 'Member \"' + AObject.Name(I) + '\" is not declared');",
            '  end;', '',
            'var', '  LBody: IAbbyJson;', '  I: Integer;', 'begin',
            "  CheckEquals('application/json', Request(0).Header('Content-Type'), 'Content-Type');",
            '  LBody := TAbbyJson.Parse(Request(0).BodyText);',
            '  if LBody.IsArray then',
            '    for I := 0 to LBody.Count - 1 do',
            '      CheckObject(LBody.Item(I))',
            '  else',
            '    CheckObject(LBody);',
            'end;', '']
        lines += body
        lines.append('initialization')
        for group in groups:
            lines.append("  RegisterAbbyTest('Generated', TestGenerated%s);" % group)
        lines.append('')
        lines.append('end.')
        return '\n'.join(lines) + '\n'


def wrap_list(names, width=100):
    out, line = [], '  '
    for i, name in enumerate(names):
        piece = name + (',' if i < len(names) - 1 else ';')
        if len(line) + len(piece) + 1 > width and line.strip():
            out.append(line.rstrip())
            line = '  '
        line += piece + ' '
    out.append(line.rstrip())
    return out


def wrap_long(line, width=110):
    if len(line) <= width:
        return line
    indent = len(line) - len(line.lstrip())
    parts, current = [], line
    while len(current) > width:
        cut = current.rfind(', ', 0, width)
        if cut <= indent + 10:
            break
        parts.append(current[:cut + 1])
        current = ' ' * (indent + 2) + current[cut + 2:]
    parts.append(current)
    return '\n'.join(parts)
