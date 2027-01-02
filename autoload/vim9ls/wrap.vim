vim9script

# vim9ls - the script level of a Vim9 script as a function
# Author: Hirohito Higashi <h.east.727@gmail.com>
# Created: 2026 Sep 10
#
# The checker defines what a script defines and compiles its functions,
# with ":source ++dryrun" or with what defs.vim leaves of it, but not the
# statements at the script level.  To have Vim compile those as well, they
# are made the body of a function that the checker appends to the script:
# what was read already (functions, classes, imports, type aliases,
# "vim9script" and what comes before it) is blanked, and so is a user
# command, which nothing defines in the checker's Vim.  A declaration
# becomes an assignment to the script variable declared already; one inside
# a block, which is no script variable, stays a declaration and is a local
# of the function.  The body has one line for each line of the script.

import autoload './parse.vim'

const BLOCKS = [parse.KIND_FUNCTION, parse.KIND_METHOD, parse.KIND_CLASS,
  parse.KIND_INTERFACE, parse.KIND_ENUM]

# "line" is a declaration; the same line as an assignment.  A "const" or
# "final" is made a local variable instead, an assignment to it would be an
# error.  A declaration without a value has nothing to check.
def Assignment(line: string): string
  var m = matchlist(line,
    '^\(\s*\)\%(export\s\+\)\=\(var\|const\|final\)\s\+\(.\{-}\)\s*\(=.*\)$')
  if m->empty()
    return ''
  endif
  var names = substitute(m[3], ':\s.*', '', '')
  if m[2] == 'var'
    return m[1] .. names .. ' ' .. m[4]
  endif
  return m[1] .. 'var ' .. names .. '_dryrun ' .. m[4]
enddef

# The lines of a parsed Vim9 script as the body of a function, see above.
export def Lines(parsed: dict<any>, lines: list<string>): list<string>
  var out = copy(lines)
  var done: dict<bool> = {}
  for s in parsed.symbols
    if index(BLOCKS, s.kind) >= 0 && s.detail != ':command'
      for lnum in range(s.line, min([s.end_line, len(out) - 1]))
        out[lnum] = ''
      endfor
    elseif s.kind == parse.KIND_MODULE
      out[s.line] = ''
    elseif (s.kind == parse.KIND_VARIABLE || s.kind == parse.KIND_CONSTANT)
        && !done->has_key(s.line) && !s->has_key('scope_start')
      done[s.line] = true
      out[s.line] = Assignment(out[s.line])
    endif
  endfor
  # A variable of a block differs from a script variable of the same name
  # declared after the block, which the function already sees, so it gets a
  # name of its own in the block.
  var declared_at: dict<number> = {}
  for s in parsed.symbols
    if (s.kind == parse.KIND_VARIABLE || s.kind == parse.KIND_CONSTANT)
        && !s->has_key('scope_start') && !declared_at->has_key(s.name)
      declared_at[s.name] = s.line
    endif
  endfor
  for s in parsed.symbols
    if s->has_key('scope_start') && declared_at->get(s.name, -1) > s.line
      for lnum in range(s.line, min([s.scope_end, len(out) - 1]))
        out[lnum] = substitute(out[lnum], '[.:$&@]\@<!\<' .. s.name .. '\>',
          s.name .. '_vim9ls', 'g')
      endfor
    endif
  endfor
  var heredoc: dict<bool> = {}
  for lnum in parsed.heredoc_lines
    heredoc[lnum] = true
  endfor
  var started = false
  var command = false
  # A line after one that ends in "(", "[" or "," goes on with the
  # expression: a capitalized word there is no command.
  var in_expr = false
  for lnum in range(len(out))
    var line = out[lnum]
    var continued = in_expr
    if line !~ '^\s*\%(#.*\)\=$'
      in_expr = line =~ '[[(,]\s*$'
    endif
    if !started
      # Up to "vim9script": comments in the legacy style at most.
      out[lnum] = ''
      started = line =~ '^\s*vim9script\>'
    elseif command && line =~ '^\s*\\'
      out[lnum] = ''
      continue
    elseif line =~ '^\s*fini\%[sh]\>'
      out[lnum] = 'return'
    elseif line =~ '^\s*\%(export\s\+\)\=type\s\+\u'
        || line =~ '^\s*\%(defc\%[ompile]\|disa\%[ssemble]\)\>'
        || line =~ '^\s*\%(scripte\%[ncoding]\|scriptv\%[ersion]\)\>'
      out[lnum] = ''
    elseif !heredoc->has_key(lnum) && !continued && UserCommand(line)
      out[lnum] = ''
      command = true
      continue
    endif
    command = false
  endfor
  # In a function a continuation line that starts in the first column, with
  # "..", is an error, which the script level does not give.  The text of a
  # heredoc stays as it is.
  for lnum in range(len(out))
    if !heredoc->has_key(lnum) && out[lnum] =~ '^\S'
      out[lnum] = ' ' .. out[lnum]
    endif
  endfor
  return out
enddef

# Whether the statement in "line" is a user command: a capitalized word
# that no operator, call or member follows.
def UserCommand(line: string): bool
  var rest = matchstr(line, '^\s*\u\w*!\=\zs.*')
  return line =~ '^\s*\u\w*' && rest =~ '^\%(\s*$\|\s\)'
    && rest !~ '^\s*\%(=\|[-+*/%.]=\|\.\.\|->\|[.[(]\)'
enddef

# test/run sets this to have every :def compiled as the script is read.
if $VIM9LS_COMPILE_CHECK != ''
  defcompile
endif

# vim: ts=2 sw=0 et
