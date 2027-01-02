vim9script

# vim9ls - completion candidates
# Author: Hirohito Higashi <h.east.727@gmail.com>
# Created: 2026 Sep 08

import autoload './parse.vim'
import autoload './refs.vim'

# LSP CompletionItemKind values.
const KIND_FUNCTION = 3
const KIND_VARIABLE = 6
const KIND_CLASS = 7
const KIND_INTERFACE = 8
const KIND_MODULE = 9
const KIND_PROPERTY = 10
const KIND_ENUM = 13
const KIND_KEYWORD = 14
const KIND_ENUM_MEMBER = 20
const KIND_CONSTANT = 21

const SYMBOL_KINDS = {
  [parse.KIND_MODULE]: KIND_MODULE,
  [parse.KIND_CLASS]: KIND_CLASS,
  [parse.KIND_METHOD]: KIND_FUNCTION,
  [parse.KIND_FIELD]: KIND_PROPERTY,
  [parse.KIND_ENUM]: KIND_ENUM,
  [parse.KIND_INTERFACE]: KIND_INTERFACE,
  [parse.KIND_FUNCTION]: KIND_FUNCTION,
  [parse.KIND_VARIABLE]: KIND_VARIABLE,
  [parse.KIND_CONSTANT]: KIND_CONSTANT,
  [parse.KIND_ENUM_MEMBER]: KIND_ENUM_MEMBER,
}

# Where the cursor is in "line", as far as completion cares: the word being
# typed, whether an option is expected, whether a command is, and what is
# before a "." when the word follows one, see refs.OwnerIn().
export def Context(line: string, col: number): dict<any>
  var before = strpart(line, 0, col)
  var prefix = matchstr(before, '[[:alnum:]_:#]*$')
  var head = strpart(before, 0, strlen(before) - strlen(prefix))
  if prefix != '' && strlen(prefix) == strlen(before)
    head = ''
  endif
  var statement = '^\s*\%(:\s*\)*\%(\h\w*!\=\s\+\)*'
  return {
    prefix: prefix,
    option: head =~ '&\%([lg]:\)\=$'
      || head =~ statement
        .. '\%(se\%[tlocal]\|setg\%[lobal]\)\s\+\%(\S\+\s\+\)*$',
    command: head =~ '^\s*\%(:\s*\)*$',
    owner: head =~ '\.$' ? refs.OwnerIn(head[: -2]) : '',
    method: head =~ '->$',
  }
enddef

# Commands taking an expression or a name the script defines, for which
# getcompletiontype() gives no type.
const SCRIPT_ARGS = {def: 1, function: 1, class: 1, enum: 1, interface: 1,
  type: 1, import: 1, throw: 1, eval: 1, defer: 1, lockvar: 1, unlockvar: 1}

# Whether the cursor at "col" in "line" is in the argument of a command that
# takes no expression, which only the client completes right: file names, the
# current value of an option.
export def InCommandArg(line: string, col: number): bool
  if refs.InInterpolation(line, col)
    return false
  endif
  # The last of the commands bars separate; "||" is an operator.
  var stmt = split(strpart(line, 0, col), '\%(\\\||\)\@<!||\@!', true)[-1]
  var rest = substitute(stmt,
    '^\s*\%(:\s*\)*\%([-+0-9.$%,;]\|''.\)*\s*', '', '')
  var word = matchstr(rest, '^\h\w*')
  while word != '' && parse.IsModifier(word)
    rest = substitute(strpart(rest, strlen(word)), '^!\=\s*', '', '')
    word = matchstr(rest, '^\h\w*')
  endwhile
  var after = substitute(strpart(rest, strlen(word)), '^!', '', '')
  # A Vim9 assignment, "x = 1", starts like a command with an argument.
  if word == '' || after !~ '^\s'
      || after =~ '^\s*\%([-+*/%.]\|\.\.\)\==\%(\s\|$\)'
    return false
  endif
  var cmd = parse.CommandOf(word)
  if cmd == ''
    # A user command, which only the client may know.
    return word =~ '^\u'
  endif
  return !SCRIPT_ARGS->has_key(cmd)
    && index(['expression', 'function', 'var'], getcompletiontype(stmt)) < 0
enddef

const CLASS_KINDS = [parse.KIND_CLASS, parse.KIND_INTERFACE, parse.KIND_ENUM]
const TYPE_KINDS = CLASS_KINDS + [parse.KIND_MODULE]

# How far up the definition of a function may have started.
const LOOKBACK = 32

# What is written at the end of "text", which follows the "(" of a function
# or the name of a declaring command: "name", "type" or "" for anything else.
# "returns" is whether a type may follow the ")".
def PlaceIn(text: string, returns: bool): string
  var place = 'name'
  var depth = 0
  for c in text
    if place == 'type' && c =~ '[(<\[{]' || place == '' && c =~ '[(\[{]'
      depth += 1
    elseif depth > 0
      if c =~ (place == 'type' ? '[)>\]}]' : '[)\]}]')
        depth -= 1
      endif
    elseif c == ')'
      var rest = matchstr(text, ')\zs[^)]*$')
      return returns && rest =~ '^\s*:' ? 'type' : ''
    elseif c == ','
      place = 'name'
    elseif c == ':' && place == 'name'
      place = 'type'
    elseif c == '='
      place = ''
    endif
  endfor
  return place
enddef

# What is written at byte "col" of line "lnum": "name" for a name that is
# being given, "type" for a type, "" for anything else.
export def Place(lines: list<string>, lnum: number, col: number,
    vim9: bool): string
  # The code up to the cursor, with the strings left out.
  def Code(line: string): string
    return refs.CodeSpans(line, vim9).code
      ->mapnew((_, s) => strpart(line, s[0], s[1] - s[0]))->join('""')
  enddef
  var before = strpart(lines[lnum], 0, col)
  var spans = refs.CodeSpans(before, vim9).code
  if spans->empty() || spans[-1][1] < strlen(before)
    return ''
  endif

  # The command of the statement on "line" and what follows it.
  def Command(line: string): list<string>
    var rest = substitute(line, '^\s*\%(:\s*\)*', '', '')
    while true
      var m = matchlist(rest, '^\(\h\w*\)!\=\s\+\(.*\)$')
      if m->empty()
        return ['', '']
      elseif !parse.IsModifier(m[1])
        return [parse.CommandOf(m[1], vim9), m[2]]
      endif
      rest = m[2]
    endwhile
    return ['', '']
  enddef

  var code = Code(before)
  var [cmd, rest] = Command(code)
  if cmd == 'def' || cmd == 'function'
    var open = stridx(rest, '(')
    return open < 0 ? 'name' : PlaceIn(rest[open + 1 :], cmd == 'def')
  elseif cmd == 'class' || cmd == 'interface' || cmd == 'enum'
    return rest =~ '^\w*$' ? 'name' : ''
  elseif cmd == 'type'
    return rest =~ '^\w*$' ? 'name' : rest =~ '^\w\+\s*=' ? 'type' : ''
  elseif cmd == 'var' || cmd == 'const' || cmd == 'final'
    # After a "=" the commas are those of the value.
    return rest =~ '=' ? '' : PlaceIn(substitute(rest, '^\[', '', ''), false)
  elseif cmd == 'for'
    return rest =~ '\sin\s' ? ''
      : PlaceIn(substitute(rest, '^\[', '', ''), false)
  endif

  # The parameters of a function may go over lines.
  for start in range(lnum - 1, max([0, lnum - LOOKBACK]), -1)
    [cmd, rest] = Command(Code(lines[start]))
    if cmd == 'def' || cmd == 'function'
      var header = strpart(rest, stridx(rest, '(') + 1)
      for at in range(start + 1, lnum - 1)
        header ..= Code(lines[at])
      endfor
      return stridx(rest, '(') < 0 || parse.HeaderEnd(header, 1)[1] == 0 ? ''
        : PlaceIn(header .. code, cmd == 'def')
    endif
  endfor
  return ''
enddef

# The symbols that can be used by their name alone at line "lnum".  "added" is
# how many lines longer the document is than when it was parsed: a block may
# start or end that much away.  "shown" is whether the cursor is in what holds
# "symbols", "members" whether that is a class.
export def Visible(symbols: list<dict<any>>, lnum: number, added: number,
    shown = true, members = false): list<dict<any>>
  var first = lnum - min([0, added])
  var last = lnum - max([0, added])
  var out: list<dict<any>> = []
  for s in symbols
    if !s->has_key('scope_start') && s.name =~ '^[sgbwt]:'
        || shown && (!members || s->get('static', false))
        && s->get('scope_start', 0) <= first
        && s->get('scope_end', last) >= last
      add(out, s)
    endif
    var is_class = index(CLASS_KINDS, s.kind) >= 0
    var is_block = is_class || s.kind == parse.KIND_FUNCTION
      || s.kind == parse.KIND_METHOD
    out += Visible(s.children, lnum, added,
      shown && (!is_block || s.line <= first && s.end_line >= last), is_class)
  endfor
  return out
enddef

def IsConstructor(symbol: dict<any>): bool
  return symbol.kind == parse.KIND_METHOD && symbol.name =~# '^new'
enddef

# The members of the class, interface or enum "owner" that go after its name.
export def ClassMembers(owner: dict<any>): list<dict<any>>
  var has_new = owner.kind == parse.KIND_CLASS && !owner->get('abstract', false)
  var found = copy(owner.children)->filter((_, s) => s->get('static', false)
    || s.kind == parse.KIND_ENUM_MEMBER || (has_new && IsConstructor(s)))
  # Without a constructor of its own the class has a default one.
  if has_new && owner.children->indexof((_, s) => IsConstructor(s)) < 0
    add(found, {name: 'new', kind: parse.KIND_METHOD, detail: ''})
  endif
  return found
enddef

# The members of "owner" that go after an object of it.
export def ObjectMembers(owner: dict<any>): list<dict<any>>
  return copy(owner.children)->filter((_, s) => !s->get('static', false)
    && s.kind != parse.KIND_ENUM_MEMBER && !IsConstructor(s))
enddef

# Whether "symbol", after a ".", fits the "place" that Place() gives.
export def Fits(symbol: dict<any>, place: string): bool
  return place == 'name' ? symbol.kind == parse.KIND_FIELD
    : place == 'type' ? index(TYPE_KINDS, symbol.kind) >= 0 : true
enddef

const TYPES = ['any', 'blob', 'bool', 'channel', 'dict', 'float', 'func',
  'job', 'list', 'number', 'object', 'string', 'tuple', 'void']

# The completion items for a type: those of Vim, and the classes, interfaces,
# enums, type aliases and imports in "symbols" and "lines".
export def TypeItems(before: string, symbols: list<dict<any>>,
    lines: list<string>): list<dict<any>>
  # A type needs white space before it: "x: number".
  if before =~ ':$'
    return []
  endif
  var prefix = matchstr(before, '\w*$')
  var aliases = matchstrlist(lines,
    '^\s*\%(export\s\+\)\=type\s\+\zs\u\w*\ze\s*=')
    ->mapnew((_, m) => ({name: m.text, kind: parse.KIND_CLASS, detail: ''}))
  var own = copy(symbols)->filter((_, s) => index(TYPE_KINDS, s.kind) >= 0)
  return Matching(TYPES->mapnew((_, t) => ({name: t})), prefix)
    ->mapnew((_, t) => ({label: t.name, kind: KIND_KEYWORD}))
    + ItemsOf(own + aliases, prefix)
enddef

# The symbols whose name "prefix" matches: its scope and autoload head, "g:"
# or "foo#bar#", as they are, the rest the way |matchfuzzy()| does.  A name
# with a ":" or "#" after that head matches only by its start: "g:var" for
# "g", "foo#bar#sub#" for "foo#bar#s".
def Matching(symbols: list<dict<any>>, prefix: string): list<dict<any>>
  var head = matchstr(prefix, '^\%(\a:\)\=\%(.*#\)\=')
  var rest = strpart(prefix, strlen(head))
  var found: list<dict<any>> = []
  var fuzzy: list<dict<any>> = []
  for s in symbols
    if strpart(s.name, 0, strlen(head)) != head
      continue
    endif
    if strpart(s.name, strlen(head)) !~ '[:#]'
      add(fuzzy, s)
    elseif strpart(s.name, 0, strlen(prefix)) == prefix
      add(found, s)
    endif
  endfor
  return found + (rest == '' ? fuzzy : matchfuzzy(fuzzy, rest, {key: 'name'}))
enddef

# What Vim completes "pat" of "type" to with "fuzzy" in 'wildoptions'.
def Completions(pat: string, type: string): list<string>
  var save_wildoptions = &wildoptions
  &wildoptions = 'fuzzy'
  try
    return getcompletion(pat, type)
  finally
    &wildoptions = save_wildoptions
  endtry
enddef

# The completion items for "symbols", those whose name "prefix" matches.
export def ItemsOf(symbols: list<dict<any>>, prefix: string): list<dict<any>>
  var items: list<dict<any>> = []
  var seen: dict<bool> = {}
  for s in Matching(symbols, prefix)
    if seen->has_key(s.name)
      continue
    endif
    seen[s.name] = true
    var item = {label: s.name, kind: SYMBOL_KINDS->get(s.kind, KIND_VARIABLE)}
    if s.detail != ''
      item.detail = s.detail
    endif
    add(items, item)
  endfor
  return items
enddef

# What getinfo() reports of each builtin, filled in as asked.  A user function
# of the server's own Vim is not one of the client's and gets an empty one.
var builtins: dict<dict<any>> = {}

def BuiltinInfo(name: string): dict<any>
  if !builtins->has_key(name)
    var info = getinfo('function', name)
    builtins[name] = info->get('kind', '') == 'builtin' ? info : {}
  endif
  return builtins[name]
enddef

# The completion items for the cursor at "col" in "line"; "symbols" is what
# can be used there and "lines" is the text of the document.
export def Items(line: string, col: number,
    symbols: list<dict<any>>, lines: list<string>): list<dict<any>>
  var ctx = Context(line, col)
  var prefix = ctx.prefix
  var items: list<dict<any>> = []
  var seen: dict<bool> = {}

  # "tag" is the help entry of a builtin, fetched by completionItem/resolve.
  def Add(label: string, kind: number, detail: string = '', tag: string = '')
    if seen->has_key(label)
      return
    endif
    seen[label] = true
    var item = {label: label, kind: kind}
    if detail != ''
      item.detail = detail
    endif
    if tag != ''
      item.data = {tag: tag}
    endif
    add(items, item)
  enddef

  if ctx.option
    for name in Completions(prefix, 'option')
      Add(name, KIND_PROPERTY, '', "'" .. name .. "'")
    endfor
    return items
  endif

  if ctx.command
    for name in Completions(prefix, 'command')
      Add(name, KIND_KEYWORD, '', ':' .. name)
    endfor
  endif
  if prefix =~ '^v:'
    # Matched loosely, a variable of another scope may come along.
    for name in Completions(prefix, 'var')
      if name =~ '^v:'
        Add(name, KIND_VARIABLE, '', name)
      endif
    endfor
  endif
  for symbol in Matching(symbols, prefix)
    Add(symbol.name, SYMBOL_KINDS->get(symbol.kind, KIND_VARIABLE),
      symbol.detail)
  endfor
  # The variables of the server's own Vim are not the client's; only the
  # names the document uses are known.
  if prefix =~ '^[gsbwt]:'
    var used = matchstrlist(lines, '\<' .. prefix[: 1] .. '\h\w*')
      ->filter((_, m) => m.text != prefix)
      ->mapnew((_, m) => ({name: m.text}))
    for v in Matching(used, prefix)
      Add(v.name, KIND_VARIABLE)
    endfor
  endif
  for name in Completions(prefix, 'function')
    var fn = substitute(name, '($', '', '')
    if !BuiltinInfo(fn)->empty()
      Add(fn, KIND_FUNCTION, '', fn .. '()')
    endif
  endfor
  return items
enddef

# Whether function "s" of the script takes an argument, which "->" fills.
def TakesArgument(s: dict<any>): bool
  return s.detail =~ '\.\.\.'
    || s.children->indexof((_, c) => c->get('param', false)) >= 0
enddef

# The completion items after "->" that "prefix" matches: the builtins that
# can be called as a method, and the functions taking an argument and the
# Funcref variables in "symbols".
export def MethodItems(prefix: string,
    symbols: list<dict<any>>): list<dict<any>>
  var items: list<dict<any>> = []
  var seen: dict<bool> = {}
  for s in Matching(symbols, prefix)
    if seen->has_key(s.name)
      continue
    endif
    if (s.kind == parse.KIND_FUNCTION && s.detail != ':command'
          && TakesArgument(s))
        || ((s.kind == parse.KIND_VARIABLE || s.kind == parse.KIND_CONSTANT)
          && s.detail =~ '^func\>')
      seen[s.name] = true
      var item = {label: s.name, kind: SYMBOL_KINDS[s.kind]}
      if s.detail != ''
        item.detail = s.detail
      endif
      add(items, item)
    endif
  endfor
  for name in Completions(prefix, 'function')
    var fn = substitute(name, '($', '', '')
    if seen->has_key(fn)
      continue
    endif
    if BuiltinInfo(fn)->get('method', 0) > 0
      seen[fn] = true
      add(items, {label: fn, kind: KIND_FUNCTION, data: {tag: fn .. '()'}})
    endif
  endfor
  return items
enddef

# test/run sets this to have every :def compiled as the script is read.
if $VIM9LS_COMPILE_CHECK != ''
  defcompile
endif

# vim: ts=2 sw=0 et
