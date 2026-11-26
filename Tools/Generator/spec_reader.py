"""Reads the Abby OpenAPI spec into the generator's model.

The spec names every schema and references them with $ref, so a record is a
named schema, or several when config.json gives them one name (the four
billing document schemas, for instance). The reader:

  - walks the live operations (deprecated and skipped ones left out) and
    notes where each schema is used: as a request body, inside one, or in
    a response;
  - unwraps a single-$ref allOf, which the spec uses to carry a description
    or a nullable flag, and merges a oneOf whose members share one name;
  - gives each number a kind (Unix seconds, count, cents, decimal), since
    the spec types every number as "number";
  - decides each record's role: read (responses only), value (written
    inside a body, every optional field able to say "absent" by itself),
    input (a top-level body, or a nested one that needs assigned-field
    sets) or page (a list envelope);
  - places records and enums into groups, shared ones into Common.
"""
import collections
import re

from naming import (fail, pascal, escape, bare, singular, words, doc, enum_value_name,
                    RECORD_MEMBERS, initials)

STRING, BOOLEAN, INT64, INTEGER, CENTS, DECIMAL = 'string', 'boolean', 'int64', 'integer', 'cents', 'decimal'
UNIX, ISO, DATE, ANYTIME, JSON, RECORD, STRINGS, RECORDS = ('unix', 'iso', 'date', 'anytime', 'json', 'record',
                                                            'strings', 'records')
SCALARS = {STRING, BOOLEAN, INT64, INTEGER, CENTS, DECIMAL, UNIX, ISO, DATE, ANYTIME, JSON}
TIMES = {UNIX, ISO, DATE, ANYTIME}
# Optional fields that can say "absent" by their own value, so a value record
# needs no assigned-field set for them: '' , a null decimal, a 0 date, no
# object (its Has flag), an empty array, a nil JSON.
ABSENT_BY_VALUE = {STRING, DECIMAL, UNIX, ISO, DATE, ANYTIME, JSON, RECORD, STRINGS, RECORDS}

PAGE_FIELDS = ['docs', 'totalDocs', 'limit', 'page', 'totalPages', 'hasNextPage', 'hasPrevPage',
               'nextPage', 'prevPage', 'countWithoutFilters']

TIME_NAME = re.compile(r'(At|Date|date)$|^date[A-Z]|Date[A-Z]')
COUNT_NAME = re.compile(r'^(page|limit|totalDocs|totalPages|nextPage|prevPage|pagingCounter|totalItems|'
                        r'count|countWithoutFilters?|count[A-Z]\w*|\w+Count|durationMs|statusCode|position|'
                        r'rank|numberOf\w+|\w+Id|id|\w+Number|number|category|priority|code)$')
MONEY_NAME = re.compile(r'(amount|Amount|price|Price|TotalTax|WithoutTax|WithTax|Taxes$|^remaining|'
                        r'^billed|^cancelled|^debit$|^credit$|Cents$|^advanceAlreadyPa|^shareCapital$)')
METHODS = ('get', 'post', 'put', 'patch', 'delete')


class Enum:
    def __init__(self, schema, values):
        self.schema = schema
        self.values = [str(v) for v in values]
        self.numeric = all(isinstance(v, (int, float)) for v in values)
        self.prefix = pascal(schema)
        self.names = {}
        self.docs = {}
        self.doc = ''
        self.skip = False
        self.group = None
        self.users = []          # 'TAbbyRecord.Field' that hold its values
        self.groups = set()

    def const(self, value):
        return 'cAbby' + self.prefix + self.names.get(value, enum_value_name(value))


class FieldType:
    def __init__(self, kind, record=None, enum=None):
        self.kind = kind
        self.record = record
        self.enum = enum

    def same(self, other):
        return self.kind == other.kind and self.record is other.record

    def pascal(self):
        return {STRING: 'string', BOOLEAN: 'Boolean', INT64: 'Int64', INTEGER: 'Integer',
                CENTS: 'TAbbyCents', DECIMAL: 'TAbbyDecimal', UNIX: 'TDateTime', ISO: 'TDateTime',
                DATE: 'TDateTime', ANYTIME: 'TDateTime', JSON: 'IAbbyJson', STRINGS: 'TAbbyStringArray',
                RECORD: self.record.type_name if self.record else '?',
                RECORDS: self.record.array_name if self.record else '?'}[self.kind]


class Field:
    def __init__(self, json_name, ftype):
        self.json = json_name
        self.type = ftype
        self.name = ''
        self.required = True
        self.nullable = False
        self.doc = ''
        self.example = None
        self.has = False         # a Has<Name> flag goes with it
        self.min_items = 0
        self.recursive = False   # a record that would contain itself: kept as JSON
        self.recursive_array = None  # the record of such a field, when it was an array
        self.schemas = []        # the schemas that declare it

    @property
    def kind(self):
        return self.type.kind


def describe(ftype):
    return ftype.kind + ('(%s %s)' % (ftype.record.name, ftype.record.schemas) if ftype.record else '')


class Body:
    """One request body an input record writes."""
    def __init__(self, schema, method):
        self.schema = schema
        self.method = method     # ToJson, ToCreateJson, ToUpdateJson
        self.operations = []     # 'POST /contact'
        self.fields = []         # json names it accepts
        self.required = set()
        self.nullable = set()


class Record:
    def __init__(self, name):
        self.name = name
        self.schemas = []
        self.fields = collections.OrderedDict()
        self.role = None         # read, value, input, page
        self.group = None
        self.groups = set()      # groups whose operations reach it
        self.bodies = []         # for an input
        self.doc = ''
        self.in_response = False
        self.in_request = False
        self.top_body = False    # a request body of its own (not flattened)
        self.item = None         # a page's docs field
        self.containers = set()  # records that hold it
        self.field_prefix = ''
        self.make = None         # the Make parameters, json names (field? marks an optional one)
        self.collections = {}    # json name -> adder name

    @property
    def type_name(self):
        return 'TAbby' + self.name

    @property
    def array_name(self):
        return 'TAbby' + self.name + 'Array'

    @property
    def array_reader(self):
        return 'Abby' + self.name + 'ArrayFromJson'

    @property
    def array_writer(self):
        return 'Abby' + self.name + 'ArrayToJson'

    @property
    def field_enum(self):
        base = self.name[:-5] if self.name.endswith('Input') else self.name
        return 'TAbby' + base + 'Field'

    def field_list(self):
        return list(self.fields.values())


class Param:
    def __init__(self, json_name, name, kind, required, where, enum=None, doc=''):
        self.json = json_name
        self.name = name         # Pascal argument, AId
        self.kind = kind
        self.required = required
        self.where = where       # path, query
        self.enum = enum
        self.doc = doc


class Operation:
    def __init__(self, op_id, method, path, tag, spec):
        self.op_id = op_id
        self.method = method.upper()
        self.path = path
        self.tag = tag
        self.spec = spec
        self.group = None
        self.name = ''
        self.doc = ''
        self.path_params = []
        self.query_args = []     # typed query arguments
        self.page_query = False  # takes a TAbbyPageQuery
        self.body = None         # ('input', Record, Body) | ('flat', Field) | ('array', Record) | None
        self.body_schema = None
        self.response = None     # ('record', R) | ('array', R) | ('strings',) | ('binary', [types]) | None
        self.status = 200
        self.custom = False


class Model:
    def __init__(self, spec, config):
        self.spec = spec
        self.config = config
        self.schemas = spec['components']['schemas']
        self.records = collections.OrderedDict()   # name -> Record
        self.record_of = {}                        # schema -> Record
        self.enums = collections.OrderedDict()     # schema -> Enum
        self.operations = []
        self.groups = []                           # group names, in config order
        self.usage = collections.defaultdict(set)  # schema -> {'body', 'request', 'response'}
        self.flattened = set()                     # body schemas sent as one argument
        self.errors = []
        self.paired = set()                        # Create/Update bodies that share one input

    # ------------------------------------------------------------------
    # Spec nodes
    # ------------------------------------------------------------------

    @staticmethod
    def ref_name(node):
        return node['$ref'].split('/')[-1]

    def unwrap(self, node):
        """(target, nullable): target is a $ref name, a list of $ref names (oneOf), or the node."""
        nullable = bool(node.get('nullable'))
        if '$ref' in node:
            return self.ref_name(node), nullable
        if 'allOf' in node:
            refs = node['allOf']
            if len(refs) != 1 or '$ref' not in refs[0]:
                fail('an allOf that is not a single $ref: %r' % node)
            return self.ref_name(refs[0]), nullable
        if 'oneOf' in node:
            return [self.ref_name(x) for x in node['oneOf']], nullable
        return node, nullable

    def is_object_schema(self, name):
        schema = self.schemas[name]
        return schema.get('type') == 'object' and 'properties' in schema

    def children(self, schema_name):
        """The object schemas a schema's properties refer to, with the property name."""
        for prop, node in self.schemas[schema_name].get('properties', {}).items():
            inner = node['items'] if node.get('type') == 'array' else node
            target, _ = self.unwrap(inner)
            names = target if isinstance(target, list) else [target] if isinstance(target, str) else []
            for name in names:
                if self.is_object_schema(name):
                    yield prop, name

    # ------------------------------------------------------------------
    # Operations and usage
    # ------------------------------------------------------------------

    def live_operations(self):
        skip = set(self.config.get('skip', []))
        for path, item in self.spec['paths'].items():
            for method in METHODS:
                op = item.get(method)
                if not op:
                    continue
                op_id = op['operationId']
                if op.get('deprecated') or op_id in skip:
                    continue
                yield path, method, op

    def mark(self, name, how, seen=None):
        seen = seen if seen is not None else set()
        if (name, how) in seen:
            return
        seen.add((name, how))
        self.usage[name].add(how)
        nested = 'request' if how in ('body', 'request') else how
        for _, child in self.children(name):
            self.mark(child, nested, seen)

    @staticmethod
    def json_content(entry):
        content = entry.get('content') or {}
        return content.get('application/json')

    def collect(self):
        tags = self.config['groups']
        for path, method, op in self.live_operations():
            tag = (op.get('tags') or ['-'])[0]
            if tag not in tags:
                fail('tag %r has no group in config.json' % tag)
            operation = Operation(op['operationId'], method, path, tag, op)
            operation.group = tags[tag]
            self.operations.append(operation)
            body = op.get('requestBody')
            if body:
                schema = self.json_content(body)['schema']
                if schema.get('type') == 'array':
                    self.mark(self.ref_name(schema['items']), 'body')
                elif '$ref' in schema:
                    operation.body_schema = self.ref_name(schema)
                    if self.flattenable(operation.body_schema):
                        self.flattened.add(operation.body_schema)
                        for _, child in self.children(operation.body_schema):
                            self.mark(child, 'request')
                    else:
                        self.mark(operation.body_schema, 'body')
                else:
                    # An inline body: one boolean, here.
                    operation.body_schema = None
            for code, entry in op.get('responses', {}).items():
                if not code.startswith('2'):
                    continue
                content = self.json_content(entry)
                if not content:
                    continue
                target = content['schema']
                if target.get('type') == 'array':
                    target = target['items']
                ref, _ = self.unwrap(target)
                for name in (ref if isinstance(ref, list) else [ref] if isinstance(ref, str) else []):
                    if self.is_object_schema(name):
                        self.mark(name, 'response')
        for group in tags.values():
            if group not in self.groups:
                self.groups.append(group)

    def flattenable(self, schema_name):
        """A body of one property that does not accept null is sent as one argument."""
        props = self.schemas[schema_name].get('properties', {})
        if len(props) != 1 or schema_name in self.config.get('noFlatten', []):
            return False
        node = list(props.values())[0]
        return not node.get('nullable')

    # ------------------------------------------------------------------
    # Records
    # ------------------------------------------------------------------

    def default_name(self, schema):
        match = re.match(r'^Read(.+)Dto$', schema)
        if match:
            return match.group(1)
        base = schema[:-3] if schema.endswith('Dto') else schema
        if 'body' in self.usage[schema] or ('request' in self.usage[schema]
                                           and 'response' not in self.usage[schema]):
            match = re.match(r'^(Create|Update)(.+)$', base)
            if match:
                other = ('Update' if match.group(1) == 'Create' else 'Create') + match.group(2) + 'Dto'
                if other in self.usage and 'body' in self.usage[other] and 'body' in self.usage[schema]:
                    self.paired.add(schema)
                    return match.group(2) + 'Input'
            if 'body' in self.usage[schema]:
                return base + 'Input'
            # Written only, beside a read schema of the same name (ReadLogoDto, LogoDto).
            if 'Read' + schema in self.usage:
                return base + 'Input'
        return base

    def make_records(self):
        names = self.config.get('records', {})
        for schema in self.usage:
            if not self.is_object_schema(schema):
                continue
            name = names.get(schema) or self.default_name(schema)
            record = self.records.get(name)
            if not record:
                record = self.records[name] = Record(name)
            elif not (schema in self.paired and record.schemas[0] in self.paired) and (
                    schema not in names or any(s not in names for s in record.schemas)):
                self.errors.append('%s and %s both get the name %s: name them in config.json "records"'
                                   % (record.schemas[0], schema, name))
            record.schemas.append(schema)
            self.record_of[schema] = record
            usage = self.usage[schema]
            record.in_response |= 'response' in usage
            record.in_request |= bool(usage & {'body', 'request'})
            record.top_body |= 'body' in usage
        if self.errors:
            fail('\n  '.join(['name clashes:'] + self.errors))
        for record in self.records.values():
            if record.in_response and record.in_request and record.top_body:
                fail('%s is both a request body and a response record (%s)' % (record.name, record.schemas))

    def enum_of(self, schema_name):
        enum = self.enums.get(schema_name)
        if not enum:
            schema = self.schemas[schema_name]
            enum = self.enums[schema_name] = Enum(schema_name, schema['enum'])
            enum.doc = doc(schema.get('description'))
        return enum

    def field_type(self, owner, prop, node):
        """The FieldType of a property, and whether it is nullable."""
        is_array = node.get('type') == 'array'
        inner = node['items'] if is_array else node
        target, nullable = self.unwrap(inner)
        nullable = nullable or bool(node.get('nullable'))
        if isinstance(target, list):
            records = {self.record_of[name].name for name in target if name in self.record_of}
            if len(records) != 1:
                fail('%s.%s: a oneOf whose members are not one record: %s' % (owner, prop, target))
            record = self.record_of[target[0]]
            return FieldType(RECORDS if is_array else RECORD, record=record), nullable
        if isinstance(target, str):
            schema = self.schemas[target]
            if 'enum' in schema:
                enum = self.enum_of(target)
                if is_array:
                    return FieldType(STRINGS, enum=enum), nullable
                return FieldType(INTEGER if enum.numeric else STRING, enum=enum), nullable
            if self.is_object_schema(target):
                record = self.record_of.get(target)
                if not record:
                    fail('%s.%s refers to %s, which no live operation reaches' % (owner, prop, target))
                return FieldType(RECORDS if is_array else RECORD, record=record), nullable
            fail('%s.%s: unexpected reference %s' % (owner, prop, target))
        kind = target.get('type')
        if kind == 'object' or kind is None:
            return FieldType(JSON), nullable
        if is_array:
            if kind != 'string':
                fail('%s.%s: an array of %s' % (owner, prop, kind))
            return FieldType(STRINGS), nullable
        if kind == 'string':
            return FieldType(self.string_kind(owner, prop, target)), nullable
        if kind == 'boolean':
            return FieldType(BOOLEAN), nullable
        if kind == 'number' or kind == 'integer':
            return FieldType(self.number_kind(owner, prop, target)), nullable
        fail('%s.%s: unexpected type %s' % (owner, prop, kind))

    def override(self, table, owner, prop):
        kinds = self.config.get(table, {})
        return kinds.get(owner + '.' + prop) or kinds.get(prop)

    def string_kind(self, owner, prop, node):
        # An override by name alone (no schema) applies to the kinds a string can take.
        forced = self.override('kinds', owner, prop)
        if forced and forced in (STRING, ISO, DATE, ANYTIME, JSON):
            return forced
        fmt = node.get('format')
        if fmt == 'date-time':
            return ISO
        if fmt == 'date':
            return DATE
        if TIME_NAME.search(prop):
            example = str(node.get('example') or '')
            if re.match(r'^\d{4}-\d{2}-\d{2}$', example):
                return DATE
            return ISO
        return STRING

    def number_kind(self, owner, prop, node):
        forced = self.override('kinds', owner, prop)
        if forced and forced in (INT64, INTEGER, CENTS, DECIMAL, UNIX, ANYTIME, JSON):
            return forced
        text = (node.get('description') or '').lower()
        if TIME_NAME.search(prop) or 'timestamp' in text:
            return UNIX
        if ('cents' in text or 'centimes' in text) and 'percent' not in text:
            return CENTS
        if MONEY_NAME.search(prop):
            return CENTS
        if COUNT_NAME.match(prop):
            return INT64
        return DECIMAL

    def build_fields(self):
        renames = self.config.get('fields', {})
        for record in self.records.values():
            counts = collections.Counter()
            for schema in record.schemas:
                props = self.schemas[schema].get('properties', {})
                required = set(self.schemas[schema].get('required', []))
                for prop, node in props.items():
                    counts[prop] += 1
                    ftype, nullable = self.field_type(schema, prop, node)
                    field = record.fields.get(prop)
                    if field is None:
                        field = record.fields[prop] = Field(prop, ftype)
                        field.example = node.get('example')
                        field.doc = doc(node.get('description'))
                        field.name = (renames.get(record.name + '.' + prop) or renames.get(schema + '.' + prop)
                                      or renames.get(prop) or pascal(prop))
                    elif not field.type.same(ftype):
                        if {field.kind, ftype.kind} <= TIMES:
                            field.type = FieldType(ANYTIME)
                        elif {field.kind, ftype.kind} == {INT64, DECIMAL}:
                            field.type = FieldType(DECIMAL)
                        else:
                            self.errors.append('%s.%s is %s in one schema and %s in %s' % (
                                record.name, prop, describe(field.type), describe(ftype), schema))
                    if field.type.enum is None and ftype.enum is not None:
                        field.type.enum = ftype.enum
                    field.nullable |= nullable
                    if prop not in required:
                        field.required = False
                    if not field.doc:
                        field.doc = doc(node.get('description'))
                    field.schemas.append(schema)
                    minimum = self.config.get('minItems', {}).get(schema + '.' + prop)
                    if minimum:
                        field.min_items = minimum
            # A field absent from one of the merged schemas is optional.
            for prop, field in record.fields.items():
                if counts[prop] < len(record.schemas):
                    field.required = False
            for field in record.fields.values():
                if field.kind in (RECORD, RECORDS):
                    field.type.record.containers.add(record.name)
        if self.errors:
            fail('\n  '.join(['type clashes:'] + self.errors))

    def find_recursion(self):
        """A record cannot hold itself: such a field stays JSON, read on demand."""
        def reaches(start, target, seen):
            for field in start.fields.values():
                if field.kind in (RECORD, RECORDS) and not field.recursive:
                    child = field.type.record
                    if child is target:
                        return True
                    if child.name not in seen:
                        seen.add(child.name)
                        if reaches(child, target, seen):
                            return True
            return False
        for record in self.records.values():
            for field in record.fields.values():
                if field.kind in (RECORD, RECORDS):
                    child = field.type.record
                    if child is record or reaches(child, record, {child.name}):
                        field.recursive = True
                        reader = ('%s.FromJson' % child.type_name if field.kind == RECORD
                                  else child.array_reader)
                        field.doc = (field.doc + ' ' if field.doc else '') + 'Read it with %s.' % reader
                        # The array reader the doc names must exist.
                        if field.kind == RECORDS:
                            field.recursive_array = child
                        field.type = FieldType(JSON)
                        field.type.enum = None

    def assign_roles(self):
        forced_inputs = set(self.config.get('inputs', []))
        for record in self.records.values():
            fields = record.fields
            if 'docs' in fields and 'totalDocs' in fields and fields['docs'].kind == RECORDS:
                record.role = 'page'
                record.item = fields['docs']
            elif record.top_body or record.name in forced_inputs:
                record.role = 'input'
            elif record.in_request:
                friendly = all(f.required or f.kind in ABSENT_BY_VALUE for f in fields.values())
                record.role = 'value' if friendly else 'input'
            else:
                record.role = 'read'
            if record.role == 'input' and record.in_response:
                fail('%s is read and needs assigned-field sets: give it the value role' % record.name)
        # A value record holding an input record is an input record too.
        changed = True
        while changed:
            changed = False
            for record in self.records.values():
                if record.role == 'value' and any(
                        f.kind in (RECORD, RECORDS) and f.type.record.role == 'input' for f in record.fields.values()):
                    if record.in_response:
                        fail('%s is read and holds an input record' % record.name)
                    record.role = 'input'
                    changed = True

    def flags(self):
        """A Has flag beside each object a response may leave out. The API sends
        null for objects the spec calls required (an organization's
        deliveryAddress), so every object of a read record gets one; a value
        record, which callers fill, only for the optional ones."""
        for record in self.records.values():
            for field in record.fields.values():
                if field.kind == RECORD and record.role in ('read', 'page'):
                    field.has = True
                elif field.kind == RECORD and record.role == 'value':
                    field.has = field.nullable or not field.required

    # ------------------------------------------------------------------
    # Inputs
    # ------------------------------------------------------------------

    def build_bodies(self):
        for op in self.operations:
            schema = op.body_schema
            if not schema or schema in self.flattened:
                continue
            record = self.record_of[schema]
            body = next((b for b in record.bodies if b.schema == schema), None)
            if body is None:
                body = Body(schema, 'ToJson')
                node = self.schemas[schema]
                body.fields = list(node.get('properties', {}).keys())
                body.required = set(node.get('required', []))
                body.nullable = {p for p, n in node.get('properties', {}).items()
                                 if self.unwrap(n.get('items', n) if n.get('type') == 'array' else n)[1]
                                 or n.get('nullable')}
                record.bodies.append(body)
            body.operations.append('%s %s' % (op.method, op.path))
        methods = self.config.get('bodyMethods', {})
        for record in self.records.values():
            if len(record.bodies) > 1:
                for body in record.bodies:
                    match = re.match(r'^(Create|Update)', body.schema)
                    body.method = methods.get(body.schema) or ('To%sJson' % match.group(1) if match else
                                                               'To%sJson' % pascal(body.schema[:-3]))
                if len({b.method for b in record.bodies}) != len(record.bodies):
                    fail('%s: two bodies write with the same method' % record.name)
            elif record.role == 'input' and not record.bodies:
                # Nested in a body: one body of its own, every field.
                body = Body(record.schemas[0], 'ToJson')
                body.fields = list(record.fields)
                body.required = {j for j, f in record.fields.items() if f.required}
                body.nullable = {j for j, f in record.fields.items() if f.nullable}
                record.bodies.append(body)

    def input_settings(self):
        makes = self.config.get('make', {})
        prefixes = self.config.get('fieldPrefixes', {})
        collections_ = self.config.get('collections', {})
        used = {prefix: name for name, prefix in prefixes.items()}
        for record in self.records.values():
            if record.name in makes:
                # false: no Make at all.
                record.make = makes[record.name] if makes[record.name] is not False else None
            elif record.role in ('input', 'value'):
                required = [j for j, f in record.fields.items() if f.required]
                if record.role == 'input':
                    sets = [b.required for b in record.bodies]
                    common = set.intersection(*sets) if sets else set()
                    required = [j for j in record.fields if j in common]
                record.make = required or None
            for key, adder in collections_.items():
                name, _, prop = key.partition('.')
                if name == record.name:
                    if prop not in record.fields or record.fields[prop].kind != RECORDS:
                        fail('collection %s is not an array of records' % key)
                    record.collections[prop] = adder
            if record.role != 'input':
                continue
            prefix = prefixes.get(record.name)
            if not prefix:
                base = record.name[:-5] if record.name.endswith('Input') else record.name
                letters = 'a' + initials(base)
                prefix = letters + 'f' if len(letters) == 2 else letters
                last = words(base)[-1].lower()
                candidates = [prefix, letters + last[1:3], letters + last[1:4]] + [
                    prefix + str(n) for n in range(2, 10)]
                prefix = next(c for c in candidates if c not in used)
            elif used.get(prefix) != record.name:
                fail('field prefix %s is used by %s and %s' % (prefix, used[prefix], record.name))
            used[prefix] = record.name
            record.field_prefix = prefix

    # ------------------------------------------------------------------
    # Names
    # ------------------------------------------------------------------

    def check_names(self):
        for record in self.records.values():
            taken = {}
            members = set(RECORD_MEMBERS)
            if record.role == 'input':
                members |= {'fassigned', 'fnulls'}
            for field in record.fields.values():
                name = field.name
                if bare(name).lower() in members:
                    name = name + '_'
                field.name = escape(bare(name))
                keys = [bare(field.name).lower()]
                if field.has:
                    keys.append('has' + bare(field.name).lower())
                if record.role == 'input':
                    keys.append('set' + bare(field.name).lower())
                for key in keys:
                    if key in taken:
                        fail('%s: %s and %s give the same Pascal name %s' % (
                            record.name, taken[key], field.json, key))
                    taken[key] = field.json

    # ------------------------------------------------------------------
    # Operations
    # ------------------------------------------------------------------

    def build_operations(self):
        settings = self.config.get('operations', {})
        params_cfg = self.config.get('params', {})
        for op in self.operations:
            cfg = settings.get(op.op_id, {})
            spec = op.spec
            op.doc = cfg.get('doc') or doc(spec.get('summary')) or doc(spec.get('description'))
            op.custom = cfg.get('custom', False)
            for param in spec.get('parameters', []):
                where = param['in']
                schema = param.get('schema') or {}
                target, _ = self.unwrap(schema.get('items', schema) if schema.get('type') == 'array' else schema)
                enum = None
                kind = STRING
                if isinstance(target, str) and 'enum' in self.schemas.get(target, {}):
                    enum = self.enum_of(target)
                elif isinstance(target, dict):
                    kind = {'number': INT64, 'boolean': BOOLEAN}.get(target.get('type'), STRING)
                if schema.get('type') == 'array':
                    kind = STRINGS
                name = params_cfg.get(op.op_id + '.' + param['name']) or params_cfg.get(param['name']) \
                    or 'A' + pascal(param['name'])
                p = Param(param['name'], name, kind, param.get('required', False), where, enum,
                          doc(param.get('description')))
                if where == 'path':
                    op.path_params.append(p)
                elif where == 'query':
                    op.query_args.append(p)
            # Path parameters in path order.
            order = re.findall(r'\{(\w+)\}', op.path)
            # The spec declares a few path parameters its path does not have.
            op.path_params = [p for p in op.path_params if p.json in order]
            op.path_params.sort(key=lambda p: order.index(p.json))
            names = {p.json for p in op.query_args}
            # An optional argument other than a string could not say "not given".
            if {'page', 'limit'} & names or len(op.query_args) > 2 or cfg.get('query') or any(
                    not p.required and p.kind != STRING for p in op.query_args):
                op.page_query = True
                op.query_args = [p for p in op.query_args if p.required and p.json not in ('page', 'limit')]
            else:
                # A few optional arguments, sent when given.
                op.query_args = [p for p in op.query_args]
            for p in op.query_args:
                if p.enum and p.kind == STRING:
                    p.enum.groups.add(op.group)
            self.operation_body(op)
            self.operation_response(op)

    def operation_body(self, op):
        body = op.spec.get('requestBody')
        if not body:
            return
        schema = self.json_content(body)['schema']
        if schema.get('type') == 'array':
            op.body = ('array', self.record_of[self.ref_name(schema['items'])])
            return
        if '$ref' not in schema:
            props = schema.get('properties', {})
            if len(props) != 1:
                fail('%s: an inline body of %d properties' % (op.op_id, len(props)))
            prop, node = list(props.items())[0]
            ftype, nullable = self.field_type(op.op_id, prop, node)
            field = Field(prop, ftype)
            field.required = prop in schema.get('required', [])
            field.name = pascal(prop)
            op.body = ('flat', field)
            return
        name = self.ref_name(schema)
        if name in self.flattened:
            node = self.schemas[name]
            prop, prop_node = list(node['properties'].items())[0]
            ftype, _ = self.field_type(name, prop, prop_node)
            field = Field(prop, ftype)
            field.required = prop in node.get('required', [])
            field.name = self.config.get('fields', {}).get(name + '.' + prop) or pascal(prop)
            field.min_items = self.config.get('minItems', {}).get(name + '.' + prop, 0)
            field.doc = doc(prop_node.get('description'))
            op.body = ('flat', field)
            return
        record = self.record_of[name]
        op.body = ('input', record, next(b for b in record.bodies if b.schema == name))

    def operation_response(self, op):
        for code, entry in op.spec.get('responses', {}).items():
            if not code.startswith('2'):
                continue
            op.status = int(code)
            content = entry.get('content') or {}
            if not content:
                continue
            if 'application/json' not in content:
                op.response = ('binary', list(content.keys()))
                return
            schema = content['application/json']['schema']
            is_array = schema.get('type') == 'array'
            target, _ = self.unwrap(schema['items'] if is_array else schema)
            name = target[0] if isinstance(target, list) else target
            if not isinstance(name, str) or name not in self.record_of:
                fail('%s: unexpected response %r' % (op.op_id, schema))
            op.response = ('array' if is_array else 'record', self.record_of[name])
            return

    def name_operations(self):
        settings = self.config.get('operations', {})
        for op in self.operations:
            cfg = settings.get(op.op_id, {})
            if cfg.get('name'):
                op.name = cfg['name']
                continue
            base = re.sub(r'^\w+?Controller_', '', op.op_id)
            base = re.sub(r'_v\d+$', '', base)
            op.name = pascal(base)
        by_group = collections.defaultdict(dict)
        for op in self.operations:
            key = op.name.lower()
            if key in by_group[op.group]:
                fail('%s: two operations named %s (%s, %s)' % (
                    op.group, op.name, by_group[op.group][key].op_id, op.op_id))
            by_group[op.group][key] = op

    # ------------------------------------------------------------------
    # Placement
    # ------------------------------------------------------------------

    def place(self):
        homes = self.config.get('homes', {})
        for op in self.operations:
            reached = []
            if op.body:
                if op.body[0] in ('input', 'array'):
                    reached.append(op.body[1])
                elif op.body[1].type.record:
                    reached.append(op.body[1].type.record)
            if op.response and op.response[0] in ('record', 'array'):
                reached.append(op.response[1])
            for record in reached:
                self.reach(record, op.group, set())
        # A record goes to the one group that reaches it, else to Common.
        for record in self.records.values():
            if record.name in homes:
                record.group = homes[record.name]
            elif len(record.groups) == 1:
                record.group = next(iter(record.groups))
            else:
                record.group = 'Common'
        # A record held by a record of another unit goes to Common, unless the
        # holder's unit already uses the held one's.
        changed = True
        while changed:
            changed = False
            for record in self.records.values():
                if record.group == 'Common' or record.name in homes:
                    continue
                for holder in record.containers:
                    other = self.records[holder]
                    if other.group != record.group:
                        record.group = 'Common'
                        changed = True
                        break
        for record in self.records.values():
            for field in record.fields.values():
                if field.type.enum is not None:
                    field.type.enum.groups.add(record.group)
                    field.type.enum.users.append('%s.%s' % (record.type_name, bare(field.name)))
        for op in self.operations:
            for p in op.path_params + op.query_args:
                if p.enum:
                    p.enum.groups.add(op.group)
            if op.body and op.body[0] == 'flat' and op.body[1].type.enum:
                op.body[1].type.enum.groups.add(op.group)
        enums_cfg = self.config.get('enums', {})
        for enum in self.enums.values():
            cfg = enums_cfg.get(enum.schema, {})
            enum.prefix = cfg.get('prefix', enum.prefix)
            enum.names = cfg.get('values', {})
            enum.docs = cfg.get('docs', {})
            enum.doc = cfg.get('doc', enum.doc)
            enum.skip = cfg.get('skip', enum.numeric)
            if 'group' in cfg:
                enum.group = cfg['group']
            elif len(enum.groups) == 1:
                enum.group = next(iter(enum.groups))
            else:
                enum.group = 'Common'

    def reach(self, record, group, seen):
        if record.name in seen:
            return
        seen.add(record.name)
        record.groups.add(group)
        for field in record.fields.values():
            if field.type.record is not None:
                self.reach(field.type.record, group, seen)

    def check_enums(self):
        consts = {}
        for enum in self.enums.values():
            if enum.skip:
                continue
            for value in enum.values:
                const = enum.const(value)
                key = const.lower()
                if key in consts and consts[key][1] != value:
                    fail('%s means %r in %s and %r in %s' % (const, consts[key][1], consts[key][0],
                                                             value, enum.schema))
                consts[key] = (enum.schema, value)

    def build(self):
        self.collect()
        self.make_records()
        self.build_fields()
        self.find_recursion()
        self.assign_roles()
        self.flags()
        self.build_bodies()
        self.input_settings()
        self.check_names()
        self.build_operations()
        self.name_operations()
        self.place()
        self.check_enums()
        docs = self.config.get('docs', {})
        for record in self.records.values():
            record.doc = docs.get(record.name, '')
            for field in record.fields.values():
                key = record.name + '.' + field.json
                if key in docs:
                    field.doc = docs[key]
        return self
