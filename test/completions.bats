#!/usr/bin/env bats

load test_helper

create_command() {
  bin="${PYENV_TEST_DIR}/bin"
  mkdir -p "$bin"
  echo "$2" > "${bin}/$1"
  chmod +x "${bin}/$1"
}

@test "command with no completion support" {
  create_command "pyenv-hello" "#!$BASH
    echo hello"
  run pyenv-completions hello
  assert_success "--help"
}

@test "command with completion support" {
  create_command "pyenv-hello" "#!$BASH
# Provide pyenv completions
if [[ \$1 = --complete ]]; then
  echo hello
else
  exit 1
fi"
  run pyenv-completions hello
  assert_success
  assert_output <<OUT
--help
hello
OUT
}

@test "forwards extra arguments" {
  create_command "pyenv-hello" "#!$BASH
# provide pyenv completions
if [[ \$1 = --complete ]]; then
  shift 1
  for arg; do echo \$arg; done
else
  exit 1
fi"
  run pyenv-completions hello happy world
  assert_success
  assert_output <<OUT
--help
happy
world
OUT
}

@test "bash completion ignores tokens after cursor" {
  mkdir -p "${PYENV_ROOT}/versions/3.12.0" "${PYENV_ROOT}/shims"
  touch "${PYENV_ROOT}/shims/python"
  chmod +x "${PYENV_ROOT}/shims/python"

  source "${_PYENV_INSTALL_PREFIX}/completions/pyenv.bash"

  COMP_WORDS=(pyenv lo 3.12.0)
  COMP_CWORD=1
  _pyenv
  assert_equal 1 "${#COMPREPLY[@]}"
  assert_equal "local" "${COMPREPLY[0]}"

  COMP_WORDS=(pyenv do "" python)
  COMP_CWORD=2
  _pyenv
  run printf '%s\n' "${COMPREPLY[@]}"
  assert_success
  assert_line "system"
  assert_line "3.12.0"
  refute_line "--environment"
  refute_line "python"

  COMP_WORDS=(pyenv do 3.12.0 "")
  COMP_CWORD=3
  _pyenv
  run printf '%s\n' "${COMPREPLY[@]}"
  assert_success
  assert_line "--environment"
  assert_line "python"
  refute_line "3.12.0"
}

@test "bash completion handles globs and spaces without changing noglob" {
  mkdir -p "${PYENV_ROOT}/shims" "${PYENV_TEST_DIR}/work"
  touch "${PYENV_ROOT}/shims/foo[12]" "${PYENV_ROOT}/shims/my tool"
  chmod +x "${PYENV_ROOT}/shims/foo[12]" "${PYENV_ROOT}/shims/my tool"
  touch "${PYENV_TEST_DIR}/work/foo1" "${PYENV_TEST_DIR}/work/foo2"
  cd "${PYENV_TEST_DIR}/work"

  source "${_PYENV_INSTALL_PREFIX}/completions/pyenv.bash"

  local noglob_off noglob_on
  noglob_off="$(set -o | grep noglob)"

  COMP_WORDS=(pyenv which foo)
  COMP_CWORD=2
  _pyenv
  assert_equal 1 "${#COMPREPLY[@]}"
  assert_equal "foo[12]" "${COMPREPLY[0]}"

  COMP_WORDS=(pyenv which "foo[1")
  COMP_CWORD=2
  _pyenv
  assert_equal 1 "${#COMPREPLY[@]}"
  assert_equal "foo[12]" "${COMPREPLY[0]}"

  COMP_WORDS=(pyenv which my)
  COMP_CWORD=2
  _pyenv
  assert_equal 1 "${#COMPREPLY[@]}"
  assert_equal "my tool" "${COMPREPLY[0]}"

  COMP_WORDS=(pyenv which --h)
  COMP_CWORD=2
  _pyenv
  assert_equal 1 "${#COMPREPLY[@]}"
  assert_equal "--help" "${COMPREPLY[0]}"

  assert_equal "$noglob_off" "$(set -o | grep noglob)"

  set -f
  noglob_on="$(set -o | grep noglob)"
  COMP_WORDS=(pyenv which foo)
  COMP_CWORD=2
  _pyenv
  assert_equal "$noglob_on" "$(set -o | grep noglob)"
  set +f
}

@test "bash completion forwards arguments with spaces under set -eu" {
  create_command "pyenv-hello" "#!$BASH
# provide pyenv completions
if [[ \$1 = --complete ]]; then
  shift 1
  for arg; do printf '%s\n' \"\$arg\"; done
fi"

  run bash -euc '
    source "$1/completions/pyenv.bash"
    COMP_WORDS=(pyenv hello "my dir" "")
    COMP_CWORD=3
    _pyenv
    printf "%s\n" "${#COMPREPLY[@]}"
    printf "%s\n" "${COMPREPLY[@]}"
    COMP_WORDS=(pyenv nonexistent "")
    COMP_CWORD=2
    _pyenv
    printf "%s\n" "${#COMPREPLY[@]}"
    COMP_WORDS=(pyenv)
    COMP_CWORD=0
    _pyenv
    printf "%s\n" "${#COMPREPLY[@]}"
    COMP_WORDS=(pyenv)
    COMP_CWORD=2
    _pyenv
    printf "%s\n" "${#COMPREPLY[@]}"
  ' _ "${_PYENV_INSTALL_PREFIX}"
  assert_success
  assert_output <<OUT
2
--help
my dir
0
0
0
OUT
}

@test "zsh completion handles ksh_arrays, sh_word_split, glob_subst, and mid-line cursor" {
  command -v zsh >/dev/null || skip "-- zsh not installed"

  mkdir -p "${PYENV_ROOT}/versions/3.12.0" "${PYENV_ROOT}/shims" "${PYENV_TEST_DIR}/work"
  touch "${PYENV_ROOT}/shims/python" "${PYENV_ROOT}/shims/foo[12]" "${PYENV_ROOT}/shims/my tool"
  chmod +x "${PYENV_ROOT}/shims/python" "${PYENV_ROOT}/shims/foo[12]" "${PYENV_ROOT}/shims/my tool"
  touch "${PYENV_TEST_DIR}/work/foo1" "${PYENV_TEST_DIR}/work/foo2"
  create_command "pyenv-hello" "#!$BASH
# provide pyenv completions
if [[ \$1 = --complete ]]; then
  shift 1
  for arg; do printf '%s\n' \"\$arg\"; done
fi"
  cd "${PYENV_TEST_DIR}/work"

  run zsh -dfc 'source "$1/completions/pyenv.zsh"' _ "${_PYENV_INSTALL_PREFIX}"
  assert_success ""

  local mode
  for mode in default ksh; do
    run zsh -dfi -o no_monitor -o no_zle -c '
      if [[ "$2" == "ksh" ]]; then
        setopt ksh_arrays sh_word_split glob_subst
      fi
      source "$1/completions/pyenv.zsh"

      read() {
        emulate -L zsh
        if [[ "$1" == "-cA" ]]; then
          eval "$2=(\"\${TEST_WORDS[@]}\")"
        elif [[ "$1" == "-cn" ]]; then
          eval "$2=\$TEST_POS"
        fi
      }

      has_reply() {
        emulate -L zsh
        local expected="$1" item
        for item in "${reply[@]}"; do
          [[ "$item" == "$expected" ]] && return 0
        done
        return 1
      }

      TEST_WORDS=(pyenv lo 3.12.0)
      TEST_POS=2
      _pyenv
      has_reply "local" || { echo "missing local"; exit 1; }
      ! has_reply "--help" || { echo "unexpected --help"; exit 1; }

      TEST_WORDS=(pyenv do "" python)
      TEST_POS=3
      _pyenv
      has_reply "3.12.0" || { echo "missing 3.12.0"; exit 1; }
      has_reply "system" || { echo "missing system"; exit 1; }
      ! has_reply "--environment" || { echo "unexpected --environment"; exit 1; }

      TEST_WORDS=(pyenv do 3.12.0 "")
      TEST_POS=4
      _pyenv
      has_reply "--environment" || { echo "missing --environment"; exit 1; }
      has_reply "python" || { echo "missing python"; exit 1; }
      ! has_reply "3.12.0" || { echo "unexpected 3.12.0"; exit 1; }

      TEST_WORDS=(pyenv)
      TEST_POS=1
      _pyenv
      (( ${#reply[@]} == 0 )) || { echo "expected empty reply for pos=1"; exit 1; }

      TEST_WORDS=(pyenv hello "my dir" "")
      TEST_POS=4
      _pyenv
      has_reply "my dir" || { echo "missing my dir"; exit 1; }
      ! has_reply "my" || { echo "unexpected split my"; exit 1; }

      TEST_WORDS=(pyenv which "")
      TEST_POS=3
      _pyenv
      has_reply "foo[12]" || { echo "missing foo[12]"; exit 1; }
      has_reply "my tool" || { echo "missing my tool"; exit 1; }
      ! has_reply "foo1" || { echo "unexpected glob foo1"; exit 1; }

      if [[ "$2" == "ksh" ]]; then
        [[ -o ksh_arrays && -o sh_word_split && -o glob_subst ]] || { echo "options mutated"; exit 1; }
      fi
      echo ok
    ' _ "${_PYENV_INSTALL_PREFIX}" "$mode" </dev/null
    assert_success
    assert_line "ok"
  done
}

@test "pwsh completion handles multi-arg, literal prefix, regex metachars, compound lines, and Matches" {
  command -v pwsh >/dev/null || skip "-- pwsh not installed"

  mkdir -p "${PYENV_ROOT}/versions/3.12.0" "${PYENV_ROOT}/versions/3.10" \
           "${PYENV_ROOT}/versions/3a12" "${PYENV_ROOT}/versions/pypy3.12-7.3" \
           "${PYENV_ROOT}/versions/foo[12]" "${PYENV_ROOT}/versions/foo1" \
           "${PYENV_ROOT}/shims"
  touch "${PYENV_ROOT}/shims/python" "${PYENV_ROOT}/shims/my tool"
  chmod +x "${PYENV_ROOT}/shims/python" "${PYENV_ROOT}/shims/my tool"
  create_command "pyenv-hello" "#!$BASH
# provide pyenv completions
if [[ \$1 = --complete ]]; then
  shift 1
  for arg; do printf '%s\n' \"\$arg\"; done
fi"

  TEST_PATH="$PATH" \
  PYENV_COMPLETION_FILE="${_PYENV_INSTALL_PREFIX}/completions/pyenv.pwsh" \
  run pwsh -nop -noni -c - <<'PS'
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$Env:PATH = $Env:TEST_PATH

$script:completer = $null
$script:registeredNative = $false
$script:registeredCommand = $null
function Register-ArgumentCompleter {
    param([switch]$Native, $CommandName, $ScriptBlock)
    $script:registeredNative = [bool]$Native
    $script:registeredCommand = $CommandName
    $script:completer = $ScriptBlock
}

Invoke-Expression (Get-Content -LiteralPath $Env:PYENV_COMPLETION_FILE -Raw)
if (-not $script:registeredNative -or $script:registeredCommand -ne 'pyenv' -or $null -eq $script:completer) {
    throw 'Argument completer was not registered for native pyenv command'
}

function Get-PyenvCommandAst {
    param([string]$Line)
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Line, [ref]$tokens, [ref]$errors)
    $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) |
        Where-Object { $_.GetCommandName() -eq 'pyenv' } |
        Select-Object -First 1
}

function Assert-Contains {
    param([object[]]$Actual, [string]$Expected, [string]$Label)
    if ($Actual -cnotcontains $Expected) {
        throw "$Label : expected '$Expected' in [$($Actual -join ', ')]"
    }
}

function Assert-NotContains {
    param([object[]]$Actual, [string]$Unexpected, [string]$Label)
    if ($Actual -ccontains $Unexpected) {
        throw "$Label : unexpected '$Unexpected' in [$($Actual -join ', ')]"
    }
}

# Multi-arg forwarding: pyenv do 3.12.0 <TAB>
$cmdAst = Get-PyenvCommandAst 'pyenv do 3.12.0 '
$out = @(& $script:completer '' $cmdAst 16 | ForEach-Object { $_.CompletionText })
Assert-Contains $out '--environment' 'multi-arg do'
Assert-Contains $out 'python' 'multi-arg do'
Assert-NotContains $out '3.12.0' 'multi-arg do'

# Numeric trailing-zero preservation: pyenv hello 3.10 <TAB>
$cmdAst = Get-PyenvCommandAst 'pyenv hello 3.10 '
$out = @(& $script:completer '' $cmdAst 17 | ForEach-Object { $_.CompletionText })
Assert-Contains $out '3.10' 'trailing-zero version'
Assert-NotContains $out '3.1' 'trailing-zero version'

# Mid-line cursor: pyenv do  python (cursor at 9)
$cmdAst = Get-PyenvCommandAst 'pyenv do  python'
$out = @(& $script:completer '' $cmdAst 9 | ForEach-Object { $_.CompletionText })
Assert-Contains $out 'system' 'mid-line do'
Assert-Contains $out '3.12.0' 'mid-line do'
Assert-NotContains $out '--environment' 'mid-line do'

# Literal prefix matching (3.12 must not match 3a12 or pypy3.12-7.3)
$cmdAst = Get-PyenvCommandAst 'pyenv local 3.12'
$out = @(& $script:completer '3.12' $cmdAst 16 | ForEach-Object { $_.CompletionText })
if ($out.Count -ne 1 -or $out[0] -cne '3.12.0') {
    throw "literal prefix: expected [3.12.0], got [$($out -join ', ')]"
}

# Regex metacharacter does not throw and matches literally
$cmdAst = Get-PyenvCommandAst 'pyenv local foo[1'
$out = @(& $script:completer 'foo[1' $cmdAst 17 | ForEach-Object { $_.CompletionText })
if ($out.Count -ne 1 -or $out[0] -cne 'foo[12]') {
    throw "regex metachar: expected [foo[12]], got [$($out -join ', ')]"
}

# Compound command with buffer-absolute cursor: echo hi; pyenv l 3.12.0
$cmdAst = Get-PyenvCommandAst 'echo hi; pyenv l 3.12.0'
$out = @(& $script:completer 'l' $cmdAst 16 | ForEach-Object { $_.CompletionText })
Assert-Contains $out 'local' 'compound line'
Assert-Contains $out 'latest' 'compound line'
Assert-NotContains $out 'global' 'compound line'
Assert-NotContains $out '--help' 'compound line'

# Quoted argument with space preserved in forwarded args and CompletionResult quoting
$cmdAst = Get-PyenvCommandAst 'pyenv hello "my dir" '
$out = @(& $script:completer '' $cmdAst 21)
$outText = @($out | ForEach-Object { $_.CompletionText })
$outList = @($out | ForEach-Object { $_.ListItemText })
Assert-Contains $outText "'my dir'" 'quoted arg CompletionText'
Assert-Contains $outList 'my dir' 'quoted arg ListItemText'
Assert-NotContains $outList 'my' 'quoted arg'

# Automatic $Matches variable is not clobbered (including quoted prefix & space quoting)
$null = 'hello' -match '(hel)'
$cmdAst = Get-PyenvCommandAst 'pyenv local "3.12'
$null = . $script:completer '"3.12"' $cmdAst 17
if ($Matches[1] -cne 'hel') {
    throw "Matches clobbered: got '$($Matches[1])'"
}

# End-to-end TabExpansion2 with real Register-ArgumentCompleter
Remove-Item Function:\Register-ArgumentCompleter
Invoke-Expression (Get-Content -LiteralPath $Env:PYENV_COMPLETION_FILE -Raw)

$tab = TabExpansion2 -inputScript 'echo hi; pyenv l 3.12.0' -cursorColumn 16
$tabOut = @($tab.CompletionMatches | ForEach-Object { $_.CompletionText })
Assert-Contains $tabOut 'local' 'TabExpansion2 compound line'
Assert-NotContains $tabOut 'global' 'TabExpansion2 compound line'
Assert-NotContains $tabOut '--help' 'TabExpansion2 compound line'

$tabQuotedVer = TabExpansion2 -inputScript 'pyenv local "3.12' -cursorColumn 17
$m = @($tabQuotedVer.CompletionMatches)
if ($m.Count -ne 1 -or $m[0].CompletionText -cne '"3.12.0"' -or $m[0].ListItemText -cne '3.12.0') {
    throw "TabExpansion2 quoted version: got [$($m | ForEach-Object { "$($_.CompletionText)/$($_.ListItemText)" })]"
}

$tabUnquotedSpace = TabExpansion2 -inputScript 'pyenv which my' -cursorColumn 14
$m = @($tabUnquotedSpace.CompletionMatches)
if ($m.Count -ne 1 -or $m[0].CompletionText -cne "'my tool'" -or $m[0].ListItemText -cne 'my tool') {
    throw "TabExpansion2 unquoted space shim: got [$($m | ForEach-Object { "$($_.CompletionText)/$($_.ListItemText)" })]"
}

$tabDblQuoteSpace = TabExpansion2 -inputScript 'pyenv which "my' -cursorColumn 15
$m = @($tabDblQuoteSpace.CompletionMatches)
if ($m.Count -ne 1 -or $m[0].CompletionText -cne '"my tool"' -or $m[0].ListItemText -cne 'my tool') {
    throw "TabExpansion2 double-quoted space shim: got [$($m | ForEach-Object { "$($_.CompletionText)/$($_.ListItemText)" })]"
}

$tabSglQuoteSpace = TabExpansion2 -inputScript "pyenv which 'my" -cursorColumn 15
$m = @($tabSglQuoteSpace.CompletionMatches)
if ($m.Count -ne 1 -or $m[0].CompletionText -cne "'my tool'" -or $m[0].ListItemText -cne 'my tool') {
    throw "TabExpansion2 single-quoted space shim: got [$($m | ForEach-Object { "$($_.CompletionText)/$($_.ListItemText)" })]"
}
PS
  assert_success ""
}
