#!/usr/bin/env bats

load test_helper

copy_src_pyenvd() {
  mkdir -p "${PYENV_ROOT}"
  cp -r "${BATS_TEST_DIRNAME}/../pyenv.d" "${PYENV_ROOT}"
}

@test "pip-rehash triggered when using 'pip'" {
  export PYENV_VERSION="3.7.14"
  create_alt_executable "example"
  create_alt_executable "pip"
  copy_src_pyenvd
  run command -v example 2> /dev/null
  assert_failure
  run pyenv-exec pip install example
  assert_success
  run command -v example 2> /dev/null
  assert_success
}

@test "pip-rehash triggered when using 'pip3'" {
  export PYENV_VERSION="3.7.14"
  create_alt_executable "example"
  create_alt_executable "pip3"
  copy_src_pyenvd
  run command -v example 2> /dev/null
  assert_failure
  run pyenv-exec pip3 install example
  assert_success
  run command -v example 2> /dev/null
  assert_success
}

@test "pip-rehash triggered when using 'pip3.x'" {
  export PYENV_VERSION="3.7.14"
  create_alt_executable "example"
  create_alt_executable "pip3.7"
  copy_src_pyenvd
  run command -v example 2> /dev/null
  assert_failure
  run pyenv-exec pip3.7 install example
  assert_success
  run command -v example 2> /dev/null
  assert_success
}

@test "pip-rehash triggered when using 'python -m pip install'" {
  export PYENV_VERSION="3.7.14"
  create_alt_executable "example"
  create_alt_executable "python"
  copy_src_pyenvd
  run command -v example 2> /dev/null
  assert_failure
  run pyenv-exec python -m pip install example
  assert_success
  run command -v example 2> /dev/null
  assert_success
}

@test "pip-rehash handles glob metacharacters in PYENV_ROOT without recursing" {
  export PYENV_VERSION="system"
  local root cmd rehash_dir count_file="${PYENV_TEST_DIR}/which-count"
  for root in "${PYENV_TEST_DIR}/py [1]" "${PYENV_TEST_DIR}/py*?"; do
    if [[ "$root" == *[*?]* ]] && ! mkdir -p "$root" 2>/dev/null; then
      continue
    fi
    export PYENV_ROOT="$root"
    export PYENV_HOOK_PATH="${PYENV_ROOT}/pyenv.d"
    copy_src_pyenvd
    # Guard against unbounded recursion across forked children if a regression occurs.
    create_hook which guard-recursion.bash <<SH
count=0
if [ -f "${count_file}" ]; then
  read -r count < "${count_file}" || true
fi
count=\$((count + 1))
printf '%s\n' "\$count" > "${count_file}"
if [ "\$count" -gt 5 ]; then
  echo "recursion limit exceeded" >&2
  exit 99
fi
SH
    rehash_dir="${PYENV_ROOT}/pyenv.d/exec/pip-rehash"

    for cmd in pip conda easy_install; do
      create_path_executable "$cmd" 'echo "ran:$0"'

      rm -f "$count_file"
      run pyenv-exec "$cmd" install example
      assert_success "ran:${PYENV_TEST_DIR}/bin/${cmd}"

      # Also exercise direct wrapper fallback with duplicate globbed dir on PATH.
      rm -f "$count_file"
      run env PYENV_REHASH_REAL_COMMAND="$cmd" \
        PATH="${rehash_dir}:${rehash_dir}:${PATH}" \
        "$BASH" -c 'unset _PYENV_REHASH_COMMAND_PATH; exec "$@"' \
        _ "${rehash_dir}/${cmd}" install example
      assert_success "ran:${PYENV_TEST_DIR}/bin/${cmd}"
    done
  done
}

@test "pip-rehash preserves PATH for system version and prepends once for managed version" {
  copy_src_pyenvd

  local first_bin="${PYENV_TEST_DIR}/first_bin"
  local second_bin="${PYENV_TEST_DIR}/second_bin"
  create_executable "$first_bin" "helper_tool" "echo first"
  create_executable "$second_bin" "helper_tool" "echo second"

  local cmd
  for cmd in pip conda easy_install; do
    create_executable "$second_bin" "$cmd" <<'SH'
printf '%s\n%s\n' "$PATH" "$(helper_tool)"
SH
  done

  export PYENV_VERSION="system"
  local saved_path="${first_bin}:${second_bin}:${PATH}"
  for cmd in pip conda easy_install; do
    PATH="$saved_path" run pyenv-exec "$cmd" install example
    assert_success
    assert_line 0 "$saved_path"
    assert_line 1 "first"
  done

  export PYENV_VERSION="3.7.14"
  create_alt_executable "pip" 'printf "%s\n" "$PATH"'
  run pyenv-exec pip install example
  assert_success "${PYENV_ROOT}/versions/3.7.14/bin:${PATH}"

  PYENV_VERSION="3.7.14:system" PATH="$saved_path" run pyenv-exec pip install example
  assert_success "${PYENV_ROOT}/versions/3.7.14/bin:${saved_path}"

  PYENV_VERSION="system:3.7.14" PATH="$saved_path" run pyenv-exec pip install example
  assert_success
  assert_line 0 "$saved_path"
  assert_line 1 "first"
}

@test "pip-rehash preserves PYENV_COMMAND_PATH from earlier exec hook and calls pyenv-which once" {
  export PYENV_VERSION="3.7.14"
  copy_src_pyenvd

  create_hook exec 00-custom.bash <<'SH'
PYENV_COMMAND_PATH="${PYENV_TEST_DIR}/custom_bin/${PYENV_COMMAND##*/}"
SH
  create_hook which count.bash <<'SH'
echo call >> "${PYENV_TEST_DIR}/which-calls"
SH

  local cmd
  for cmd in pip conda easy_install; do
    create_alt_executable "$cmd" "echo original"
    create_executable "${PYENV_TEST_DIR}/custom_bin" "$cmd" 'echo "custom:$0"'
    create_alt_executable "example_${cmd}"
    rm -f "${PYENV_TEST_DIR}/which-calls"

    run command -v "example_${cmd}" 2> /dev/null
    assert_failure
    run pyenv-exec "$cmd" install "example_${cmd}"
    assert_success "custom:${PYENV_TEST_DIR}/custom_bin/${cmd}"
    run command -v "example_${cmd}" 2> /dev/null
    assert_success
    run cat "${PYENV_TEST_DIR}/which-calls"
    assert_success "call"
  done
}

@test "pip-rehash does not leak internal environment variables" {
  export PYENV_VERSION="3.7.14"
  copy_src_pyenvd

  local cmd
  for cmd in pip conda easy_install python; do
    create_alt_executable "$cmd" <<'SH'
printf 'real=%s path=%s\n' "${PYENV_REHASH_REAL_COMMAND-<unset>}" "${_PYENV_REHASH_COMMAND_PATH-<unset>}"
SH
  done

  run pyenv-exec pip install pkg
  assert_success "real=<unset> path=<unset>"
  run pyenv-exec python -m pip install pkg
  assert_success "real=<unset> path=<unset>"
  run pyenv-exec conda install pkg
  assert_success "real=<unset> path=<unset>"
  run pyenv-exec easy_install pkg
  assert_success "real=<unset> path=<unset>"
}

@test "pip-rehash handles zero arguments, duplicate PYENV_HOOK_PATH, and self-recursion guard" {
  bats_require_minimum_version 1.5.0
  export PYENV_VERSION="3.7.14"
  copy_src_pyenvd

  local cmd
  for cmd in pip conda easy_install; do
    create_alt_executable "$cmd" 'echo "argc=$#"'
    run pyenv-exec "$cmd"
    assert_success "argc=0"
  done

  create_alt_executable "dup_example"
  PYENV_HOOK_PATH="${PYENV_ROOT}/pyenv.d:${PYENV_ROOT}/pyenv.d" run pyenv-exec pip install dup_example
  assert_success "argc=2"
  run command -v dup_example 2> /dev/null
  assert_success

  mkdir -p "${PYENV_TEST_DIR}/symlink_bin"
  ln -s "${PYENV_ROOT}/pyenv.d/exec/pip-rehash/pip" "${PYENV_TEST_DIR}/symlink_bin/pip"
  run -127 env _PYENV_REHASH_COMMAND_PATH="${PYENV_TEST_DIR}/symlink_bin/pip" \
    "${PYENV_ROOT}/pyenv.d/exec/pip-rehash/pip" install example
  assert_failure
}

assert_rehashes() {
  local shim="$1"
  shift
  create_alt_executable "$shim"
  rm -f "${PYENV_ROOT}/shims/${shim}"
  run command -v "$shim" 2> /dev/null
  assert_failure
  run pyenv-exec "$@"
  assert_success
  run command -v "$shim" 2> /dev/null
  assert_success
}

assert_does_not_rehash() {
  local shim="$1"
  shift
  create_alt_executable "$shim"
  rm -f "${PYENV_ROOT}/shims/${shim}"
  run command -v "$shim" 2> /dev/null
  assert_failure
  run pyenv-exec "$@"
  assert_success "real=<unset> path=<unset>"
  run command -v "$shim" 2> /dev/null
  assert_failure
}

@test "pip-rehash triggered for free-threaded pip, easy_install, and python variants" {
  export PYENV_VERSION="3.13.0t"
  copy_src_pyenvd

  local cmd
  for cmd in pip3.13t pip3.14t easy_install3.13t python3.13t pypy3; do
    create_alt_executable "$cmd"
  done

  assert_rehashes "ex_pip313t" pip3.13t install ex_pip313t
  assert_rehashes "ex_pip314t" pip3.14t install ex_pip314t
  assert_rehashes "ex_ei313t" easy_install3.13t ex_ei313t
  assert_rehashes "ex_py313t" python3.13t -m pip install ex_py313t
  assert_rehashes "ex_pypy3" pypy3 -m pip install ex_pypy3
}

@test "pip-rehash triggered for python -m pip option variations" {
  export PYENV_VERSION="3.7.14"
  create_alt_executable "python"
  copy_src_pyenvd

  assert_rehashes "ex_attached" python -mpip install ex_attached
  assert_rehashes "ex_bundled" python -um pip install ex_bundled
  assert_rehashes "ex_bundled_attached" python -umpip install ex_bundled_attached
  assert_rehashes "ex_flags" python -E -s -m pip install ex_flags
  assert_rehashes "ex_W_sep" python -W ignore -m pip install ex_W_sep
  assert_rehashes "ex_W_att" python -Wignore -m pip install ex_W_att
  assert_rehashes "ex_X_sep" python -X utf8 -m pip install ex_X_sep
  assert_rehashes "ex_X_att" python -Ximporttime -m pip install ex_X_att
  assert_rehashes "ex_pyc_sep" python --check-hash-based-pycs always -m pip install ex_pyc_sep
  assert_rehashes "ex_pyc_eq" python --check-hash-based-pycs=always -m pip install ex_pyc_eq

  # Verify uninstall removes stale shim via pyenv-rehash.
  rm -f "${PYENV_ROOT}/versions/3.7.14/bin/ex_attached"
  run pyenv-exec python -mpip uninstall -y ex_attached
  assert_success
  run command -v ex_attached 2> /dev/null
  assert_failure
}

@test "pip-rehash does not hijack non-Python commands with -m pip arguments" {
  export PYENV_VERSION="3.7.14"
  create_alt_executable "ansible" <<'SH'
printf 'real=%s path=%s\n' "${PYENV_REHASH_REAL_COMMAND-<unset>}" "${_PYENV_REHASH_COMMAND_PATH-<unset>}"
SH
  copy_src_pyenvd

  create_alt_executable "ex_ansible"
  run command -v ex_ansible 2> /dev/null
  assert_failure
  run pyenv-exec ansible all -m pip -a install
  assert_success "real=<unset> path=<unset>"
  run command -v ex_ansible 2> /dev/null
  assert_failure
}

@test "pip-rehash ignores -m pip after -c, --, -, script, or non-pip module" {
  export PYENV_VERSION="3.7.14"
  create_alt_executable "python" <<'SH'
printf 'real=%s path=%s\n' "${PYENV_REHASH_REAL_COMMAND-<unset>}" "${_PYENV_REHASH_COMMAND_PATH-<unset>}"
SH
  copy_src_pyenvd

  assert_does_not_rehash "ex_c" python -c " -m pip " install
  assert_does_not_rehash "ex_uc" python -uc " -m pip " install
  assert_does_not_rehash "ex_c_att" python "-c -m pip " install
  assert_does_not_rehash "ex_script" python script.py -m pip install
  assert_does_not_rehash "ex_ddash" python -- -m pip install
  assert_does_not_rehash "ex_stdin" python - -m pip install
  assert_does_not_rehash "ex_W_m" python -W -m pip install
  assert_does_not_rehash "ex_other_mod" python -m pipenv install
  assert_does_not_rehash "ex_other_att" python -mpipenv install
  assert_does_not_rehash "ex_version" python -V -m pip install
  assert_does_not_rehash "ex_empty_arg" python "" -m pip install
  assert_does_not_rehash "ex_trailing_m" python -m
  assert_does_not_rehash "ex_trailing_W" python -W
}
