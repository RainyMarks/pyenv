_pyenv() {
  COMPREPLY=()
  local word="${COMP_WORDS[COMP_CWORD]:-}"
  local completions=""

  if [ "$COMP_CWORD" -eq 1 ]; then
    completions="$(pyenv commands)" || true
  elif [ "$COMP_CWORD" -gt 1 ]; then
    local words=("${COMP_WORDS[@]:1:COMP_CWORD-1}")
    if [ "${#words[@]}" -gt 0 ]; then
      completions="$(pyenv completions "${words[@]}")" || true
    fi
  else
    return 0
  fi

  local item
  while IFS= read -r item; do
    if [[ -n "$item" && "$item" == "$word"* ]]; then
      COMPREPLY+=("$item")
    fi
  done <<< "$completions"
}

complete -F _pyenv pyenv
