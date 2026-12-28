if [[ ${BASH_SOURCE[0]} == */* ]]; then
  PYENV_PIP_REHASH_ROOT="${BASH_SOURCE[0]%/*}/pip-rehash"
else
  PYENV_PIP_REHASH_ROOT="./pip-rehash"
fi
PYENV_REHASH_COMMAND="${PYENV_COMMAND:-}"
PYENV_REHASH_COMMAND="${PYENV_REHASH_COMMAND##*/}"

# Remove any version information, from e.g. "pip2", "pip3.10", or "pip3.13t".
if [[ $PYENV_REHASH_COMMAND =~ ^(pip|easy_install)[23](\.[0-9]+)?t?$ ]]; then
  PYENV_REHASH_COMMAND="${BASH_REMATCH[1]}"
# Check whether a Python interpreter is invoked with `-m pip` / `-mpip`.
elif [ "$#" -gt 1 ] && [[ $PYENV_REHASH_COMMAND =~ ^(pythonw?|pypy|pyston|graalpy|jython)([23](\.[0-9]+)?t?)?$ ]]; then
  _pyenv_pip_rehash_is_pip_module() {
    shift
    local arg rest opt mod
    while [ "$#" -gt 0 ]; do
      arg="$1"
      shift
      case "$arg" in
        - | --)
          return 1
          ;;
        --check-hash-based-pycs)
          [ "$#" -gt 0 ] || return 1
          shift
          ;;
        --check-hash-based-pycs=*)
          ;;
        --*)
          return 1
          ;;
        -*)
          rest="${arg#-}"
          while [ -n "$rest" ]; do
            opt="${rest:0:1}"
            rest="${rest:1}"
            case "$opt" in
              m)
                if [ -n "$rest" ]; then
                  mod="$rest"
                else
                  [ "$#" -gt 0 ] || return 1
                  mod="$1"
                fi
                [[ $mod == "pip" ]] && return 0 || return 1
                ;;
              c | h | '?' | V)
                return 1
                ;;
              W | X | Q)
                if [ -z "$rest" ]; then
                  [ "$#" -gt 0 ] || return 1
                  shift
                fi
                break
                ;;
            esac
          done
          ;;
        *)
          return 1
          ;;
      esac
    done
    return 1
  }
  if _pyenv_pip_rehash_is_pip_module "$@"; then
    PYENV_REHASH_COMMAND="pip"
  fi
  unset -f _pyenv_pip_rehash_is_pip_module
fi

if [ -z "${_PYENV_PIP_REHASH_ACTIVE:-}" ] \
  && [ -n "$PYENV_REHASH_COMMAND" ] \
  && [ -f "${PYENV_PIP_REHASH_ROOT}/${PYENV_REHASH_COMMAND}" ] \
  && [ -x "${PYENV_PIP_REHASH_ROOT}/${PYENV_REHASH_COMMAND}" ] \
  && ! [ "${PYENV_COMMAND_PATH:-}" -ef "${PYENV_PIP_REHASH_ROOT}/${PYENV_REHASH_COMMAND}" ]; then
  _PYENV_PIP_REHASH_ACTIVE=1
  if [ -n "${PYENV_COMMAND_PATH:-}" ]; then
    export _PYENV_REHASH_COMMAND_PATH="${PYENV_COMMAND_PATH}"
  else
    unset _PYENV_REHASH_COMMAND_PATH
    export PYENV_REHASH_REAL_COMMAND="${PYENV_COMMAND:+${PYENV_COMMAND##*/}}"
  fi
  PYENV_COMMAND_PATH="${PYENV_PIP_REHASH_ROOT}/${PYENV_REHASH_COMMAND}"
fi
