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
