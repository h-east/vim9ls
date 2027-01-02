vim9script

# Tests for completion candidates
# Author: Hirohito Higashi <h.east.727@gmail.com>
# Created: 2026 Dec 31

import autoload '../autoload/vim9ls/complete.vim'

def Place(lines: list<string>, vim9 = true): string
  return complete.Place(lines, len(lines) - 1, strlen(lines[-1]), vim9)
enddef

def g:Test_place()
  for line in ['var x', '  const x', 'final ', 'var [a, b', 'for i',
      'for [k, v', 'def Fu', 'export def F(a', 'def F(a: number, b',
      'def F(a: dict<any>, b', 'def F(a = G(1, 2), b', 'static def F(...a',
      'class A', 'abstract class A', 'enum E', 'interface I', 'type T',
      'var x: number', 'def F(s = "a:b", c']
    assert_equal(line == 'var x: number' ? 'type' : 'name', Place([line]), line)
  endfor
  for line in ['var x: ', 'var x: dict<', 'var x: func(number, s', 'var [a: n',
      'for i: n', 'def F(a: ', 'def F(a: dict<list<n', 'def F(): ',
      'def F(a: number): func(n', 'type T = l', 'def F(a: func(n): b']
    assert_equal('type', Place([line]), line)
  endfor
  for line in ['var x = ', 'var x: list<number> = [1, ', 'var x = a ? b : c',
      'for i in ', 'def F(a = ', 'def F(a = {b: ', 'echo x', 'F(a: ', 'x = ',
      'class A extends ', '# var x', 'echo "var x', 'defer F', 'variable',
      'type = l', 'class = x']
    assert_equal('', Place([line]), line)
  endfor
  for line in ['function Fo', 'fu! s:F(a, b', 'const x']
    assert_equal('name', Place([line], false), line)
  endfor
  assert_equal('', Place(['function F(a) abort'], false))
  assert_equal('', Place(['let x'], false))

  # Parameters over lines.
  assert_equal('name', Place(['def F(a: number,  # one', '    b']))
  assert_equal('type', Place(['def F(a: number,', '    b: ']))
  assert_equal('type', Place(['def F(a: number,', '    b: string): ']))
  assert_equal('', Place(['def F(a: number)', '  b']))
  assert_equal('', Place(['def F(a: number,', '    b: string)', '  x ? y : ']))
enddef
