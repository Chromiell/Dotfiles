; Rainbow delimiters for Vim script, ported to the rewritten tree-sitter-vim
; grammar used by nvim-treesitter (main, Dec 2026). The upstream
; `queries/vim/rainbow-delimiters.scm` still uses the old misspelled
; `dictionnary` node and removal-era unary/binary/ternary wrapper patterns, so
; it fails to compile with the current parser. Parenthesised expressions now
; have their own uniform `parenthesized_expression` node.

(list
  "[" @delimiter
  "]" @delimiter) @container

(dictionary
  "{" @delimiter
  "}" @delimiter) @container

(call_expression
  "(" @delimiter
  ")" @delimiter) @container

(parenthesized_expression
  "(" @delimiter
  ")" @delimiter) @container
