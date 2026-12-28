if [[ ! -o interactive ]]; then
    return
fi

compctl -K _pyenv pyenv

_pyenv() {
  emulate -L zsh
  local -a words
  local completions pos
  read -cA words
  read -cn pos

  if (( pos == 2 )); then
    completions="$(pyenv commands)"
  elif (( pos > 2 )); then
    completions="$(pyenv completions "${(@)words[2,pos-1]}")"
  else
    reply=()
    return 0
  fi

  reply=(${(ps:\n:)completions})
}
