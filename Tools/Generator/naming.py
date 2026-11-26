"""Names, comments and Pascal literals for the Abby generator.

Forked from the Pennylane generator's helpers. Pascal identifiers are ASCII
and case-insensitive, so every clash check below compares lowercase names.
"""
import re

RESERVED = set('''and array as asm begin case class const constructor destructor dispinterface div do
downto else end except exports file finalization finally for function goto if implementation in inherited
initialization inline interface is label library mod nil not object of or out packed procedure program
property raise record repeat resourcestring set shl shr string then threadvar to try type unit until uses
var while with xor operator absolute'''.split())

# Names a record member must not take: the methods the generator writes, and
# the routines their bodies call, which a field of that name would hide.
RECORD_MEMBERS = {'fromjson', 'tojson', 'json', 'empty', 'clear', 'unset', 'assign', 'isnull',
                  'assignedfields', 'make', 'buildjson',
                  'default', 'assigned', 'copy', 'length', 'setlength', 'high', 'low', 'include',
                  'exclude', 'result', 'exit', 'continue', 'break', 'self', 'ord', 'chr', 'trim',
                  'format', 'inttostr', 'sametext', 'items'}

FRENCH_WORDS = re.compile(
    r"\b(le|la|les|des|du|une|est|sont|pour|avec|sans|dans|par|sur|qui|que|lors|si|ou|et|"
    r"montant|nombre|facture|factures|remise|ligne|lignes|entreprise|utilisateur|"
    r"centimes|reste|payer|jamais|uniquement|dernier|derniere)\b", re.IGNORECASE)


def fail(message):
    raise SystemExit('generate.py: ' + message)


def words(text):
    return [w for w in re.split(r'[^A-Za-z0-9]+', re.sub(r'([a-z0-9])([A-Z])', r'\1_\2', text)) if w]


def pascal(text):
    """customer_invoice_id -> CustomerInvoiceId; getBillingById -> GetBillingById."""
    result = ''.join(w[0].upper() + w[1:] for w in words(text))
    if not result:
        result = 'Value'
    if result[0].isdigit():
        result = 'N' + result
    return result


def escape(name):
    """A Pascal identifier, escaped with & when it is a reserved word."""
    if name.lower() in RESERVED:
        return '&' + name
    return name


def bare(name):
    return name[1:] if name.startswith('&') else name


def singular(text):
    if text.endswith('ies'):
        return text[:-3] + 'y'
    if text.endswith('sses') or text.endswith('xes'):
        return text[:-2]
    if text.endswith('s') and not text.endswith('ss'):
        return text[:-1]
    return text


def enum_value_name(value):
    """fr_FR -> FrFr; FR_2000 -> Fr2000; three_time_legal_rate -> ThreeTimeLegalRate; createdAt -> CreatedAt."""
    parts = words(str(value))
    out = ''
    for i, part in enumerate(parts):
        piece = part[0].upper() + part[1:].lower() if not part.isdigit() else part
        if i > 0 and part[0].isdigit() and parts[i - 1][-1].isdigit():
            out += '_'
        out += piece
    return out or 'Empty'


def initials(name):
    return ''.join(w[0].lower() for w in words(name))


def ascii_text(text):
    text = (text or '').replace('’', "'").replace('‘', "'").replace('“', '"')
    text = text.replace('”', '"').replace('–', '-').replace('—', '-').replace('…', '...')
    text = text.replace('€', 'EUR').replace(' ', ' ')
    text = ''.join(c if 32 <= ord(c) < 127 else ' ' for c in text)
    return re.sub(r'\s+', ' ', text).strip()


def is_french(text):
    if not text:
        return False
    if re.search(r'[À-ÿ]', text):
        return True
    return len(FRENCH_WORDS.findall(text)) >= 2


def doc(text, limit=160):
    """A one-line XML doc comment text: English, ASCII, no markup, first sentence."""
    if not text or is_french(text):
        return ''
    text = ascii_text(text)
    text = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', text)
    text = text.replace('&', 'and').replace('<', '(').replace('>', ')').replace('`', '"')
    text = text.replace('{', '(').replace('}', ')')
    text = re.sub(r'^[>#* ]+', '', text)
    match = re.match(r'(.+?[.!?])(\s|$)', text)
    if match:
        text = match.group(1)
    if len(text) > limit:
        text = text[:limit].rsplit(' ', 1)[0] + '...'
    if text and not text.endswith(('.', '!', '?', '...')):
        text += '.'
    return text[0].upper() + text[1:] if text else ''


def comment_safe(text):
    """Text that can go inside a { } block comment."""
    return text.replace('{', '<').replace('}', '>')


def pascal_string(text):
    return "'" + text.replace("'", "''") + "'"


def pascal_literal(text, indent='    ', width=90):
    """A string literal split into pieces of at most width characters."""
    if text == '':
        return "''"
    chunks = [text[i:i + width] for i in range(0, len(text), width)]
    return ('\n' + indent + '+ ').join(pascal_string(c) for c in chunks)


def wrap(line, indent, width=110):
    """Breaks a routine heading between its parameters to keep it under width columns."""
    if len(line) <= width or '(' not in line:
        return [line]
    head, _, rest = line.partition('(')
    params = rest.split('; ')
    lines, current = [], head + '('
    for i, param in enumerate(params):
        piece = param + ('; ' if i < len(params) - 1 else '')
        if len(current) + len(piece.rstrip()) > width and current.strip() != head.strip() + '(':
            lines.append(current.rstrip())
            current = indent + '  ' + piece
        else:
            current += piece
    lines.append(current.rstrip())
    return lines


def wrap_text(text, indent, width=100):
    """Breaks prose into comment lines."""
    out, line = [], ''
    for word in text.split():
        if line and len(line) + 1 + len(word) > width:
            out.append(indent + line)
            line = word
        else:
            line = (line + ' ' + word) if line else word
    if line:
        out.append(indent + line)
    return out
