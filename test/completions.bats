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

