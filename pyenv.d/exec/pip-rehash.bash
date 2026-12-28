if [[ ${BASH_SOURCE[0]} == */* ]]; then
  PYENV_PIP_REHASH_ROOT="${BASH_SOURCE[0]%/*}/pip-rehash"
else
  PYENV_PIP_REHASH_ROOT="./pip-rehash"
fi
PYENV_REHASH_COMMAND="${PYENV_COMMAND:-}"
PYENV_REHASH_COMMAND="${PYENV_REHASH_COMMAND##*/}"

# Remove any version information, from e.g. "pip2" or "pip3.10".
if [[ $PYENV_REHASH_COMMAND =~ ^(pip|easy_install)[23](\.[0-9]+)?$ ]]; then
  PYENV_REHASH_COMMAND="${BASH_REMATCH[1]}"
# Check for ` -m pip ` in arguments
elif [[ "$*" =~ [[:space:]]-m[[:space:]]pip[[:space:]] ]]; then
  PYENV_REHASH_COMMAND="pip"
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
