#!/usr/bin/env bash
# Compare pyenv variants on a make-fixture.sh setup.
#
# Usage: W=<workdir> bench3.sh
#   <workdir>/<variant>/            pyenv source trees (VARIANTS, default "master pr new")
#   <workdir>/pyenv-virtualenv/     pyenv-virtualenv checkout
# Env: N_SHIM N_INIT N_PROMPT FIXTURE_FLAG(--large) SCRIPT_BASH_DIR(dir with the bash
#      that `#!/usr/bin/env bash' should pick) OUT(results dir) COUNT(1: also count processes)
# The driver needs Bash 5+ (EPOCHREALTIME).
set -euo pipefail

W="${W:?}"
read -r -a VARIANTS <<< "${VARIANTS:-master pr new}"
N_SHIM="${N_SHIM:-200}"
N_INIT="${N_INIT:-40}"
N_PROMPT="${N_PROMPT:-100}"
FIXTURE_FLAG="${FIXTURE_FLAG---large}"
OUT="${OUT:-$W/results}"
COUNT="${COUNT:-1}"
BASE_PATH="${SCRIPT_BASH_DIR:+$SCRIPT_BASH_DIR:}/usr/bin:/bin"
SYSBIN="$W/sysbin"
PROJ="$W/proj"
TRUE_BIN="$(type -P true)"
DRIVER_BASH="$BASH"

mkdir -p "$OUT" "$SYSBIN"
cp "$TRUE_BIN" "$SYSBIN/python3"
RAW="$OUT/raw.tsv"
: > "$RAW"

# ── fixtures ──────────────────────────────────────────────────────────
setup_root() { # <variant> <kind: core|venv>
  local v="$1" kind="$2" root="$W/roots/$1-$2" env ver f
  rm -rf "$root"
  mkdir -p "$root"
  bash "$W/master/tools/bench/make-fixture.sh" "$root" $FIXTURE_FLAG >/dev/null
  # What pyenv-virtualenv checks to recognize a venv
  for env in "$root"/versions/*/envs/*; do
    [ -d "$env" ] || continue
    ver="${env#"$root"/versions/}"; ver="${ver%%/*}"
    touch "$env/bin/activate"
    echo "home = $root/versions/$ver/bin" > "$env/pyvenv.cfg"
  done
  # A real, cheap executable to run through the shims
  for f in "$root"/versions/*/bin/python3 "$root"/versions/*/envs/*/bin/python3; do
    [ -L "$f" ] || cp -f "$TRUE_BIN" "$f"
  done
  if [ "$kind" = venv ]; then
    mkdir -p "$root/plugins"
    ln -s "$W/pyenv-virtualenv" "$root/plugins/pyenv-virtualenv"
  fi
  echo 3.12.0 > "$root/version"
  env -i HOME="$HOME" PATH="$W/$v/bin:$BASE_PATH" PYENV_ROOT="$root" pyenv rehash
}

setup_proj() {
  rm -rf "$PROJ"
  mkdir -p "$PROJ/none" "$PROJ/local/a/b/c/d" "$PROJ/venv" "$PROJ/plain" "$PROJ/venv2"
  echo 3.11.0 > "$PROJ/local/.python-version"
  echo myproject > "$PROJ/venv/.python-version"
  echo web-api > "$PROJ/venv2/.python-version"
  echo 3.12.0 > "$PROJ/plain/.python-version"
}

env_for() { # <variant> <kind>
  echo "HOME=$HOME PYENV_ROOT=$W/roots/$1-$2 PATH=$W/roots/$1-$2/shims:$W/$1/bin:$SYSBIN:$BASE_PATH"
}

stats() { # reads microseconds, prints n median mean p10 p90 in ms
  sort -n | awk '{a[NR]=$1; s+=$1} END {
    if (NR == 0) { print "0\t-\t-\t-\t-"; exit }
    m = (NR % 2) ? a[(NR+1)/2] : (a[NR/2] + a[NR/2+1]) / 2
    p10 = a[int(NR*0.1) > 0 ? int(NR*0.1) : 1]; p90 = a[int(NR*0.9) > 0 ? int(NR*0.9) : 1]
    printf "%d\t%.2f\t%.2f\t%.2f\t%.2f\n", NR, m/1000, s/NR/1000, p10/1000, p90/1000 }'
}

# ── process counting ──────────────────────────────────────────────────
count_procs() { # <label> <variant> <cmd...>; runs cmd under strace
  local label="$1" v="$2" tmp
  shift 2
  [ "$COUNT" = 1 ] || return 0
  tmp="$(mktemp)"
  strace -f -qq -e trace=execve,clone,clone3,fork,vfork -o "$tmp" "$@" >/dev/null 2>&1 || true
  local execs scripts forks
  execs=$(grep -c 'execve(.*= 0$' "$tmp" || true)
  scripts=$(grep 'execve(.*= 0$' "$tmp" | grep -cE 'execve\("[^"]*(/libexec/pyenv[^"]*|/bin/pyenv[^"]*|/shims/[^"]*)"' || true)
  forks=$(grep -cE '(clone|clone3|fork|vfork)\(.*= [0-9]+$' "$tmp" || true)
  printf 'count\t%s\t%s\t%s\t%s\t%s\n' "$label" "$v" "$execs" "$scripts" "$forks" >> "$OUT/counts.tsv"
  rm -f "$tmp"
}

# ── scenarios ─────────────────────────────────────────────────────────
shim_once() { # <variant> <kind> <dir> <extra env>
  local v="$1" kind="$2" dir="$3" extra="$4" t0 t1
  # shellcheck disable=SC2046
  ( cd "$dir"; eval "export $(env_for "$v" "$kind") $extra"
    t0=$EPOCHREALTIME
    "$PYENV_ROOT/shims/python3" -c pass
    t1=$EPOCHREALTIME
    echo $(( ${t1/./} - ${t0/./} )) )
}

run_shim() { # <label> <kind> <dir> <extra env>
  local label="$1" kind="$2" dir="$3" extra="$4" i v
  for v in "${VARIANTS[@]}"; do shim_once "$v" "$kind" "$dir" "$extra" >/dev/null; done # warm up
  for ((i = 0; i < N_SHIM; i++)); do
    for v in "${VARIANTS[@]}"; do
      printf '%s\t%s\t%s\n' "$label" "$v" "$(shim_once "$v" "$kind" "$dir" "$extra")" >> "$RAW"
    done
  done
  for v in "${VARIANTS[@]}"; do
    count_procs "$label" "$v" env -i $(env_for "$v" "$kind") $extra \
      "$DRIVER_BASH" -c 'cd "$1" && exec "$PYENV_ROOT/shims/python3" -c pass' _ "$dir"
  done
}

init_script='t0=$EPOCHREALTIME; eval "$(pyenv init - bash)"; [ -z "$1" ] || eval "$(pyenv virtualenv-init -)"; t1=$EPOCHREALTIME; echo $(( ${t1/./} - ${t0/./} ))'

run_init() { # <label> <kind> <with virtualenv-init: ""|1>
  local label="$1" kind="$2" venv="$3" i v
  for ((i = 0; i < N_INIT; i++)); do
    for v in "${VARIANTS[@]}"; do
      printf '%s\t%s\t%s\n' "$label" "$v" \
        "$(cd "$PROJ/none" && env -i $(env_for "$v" "$kind") "$DRIVER_BASH" --norc --noprofile -c "$init_script" _ "$venv")" >> "$RAW"
    done
  done
  for v in "${VARIANTS[@]}"; do
    count_procs "$label" "$v" env -i $(env_for "$v" "$kind") "$DRIVER_BASH" --norc --noprofile -c "cd '$PROJ/none'; $init_script" _ "$venv"
  done
}

# Per-prompt cost of pyenv-virtualenv's hook. <dirs> are visited in turn, one per prompt.
prompt_script='
eval "$(pyenv init - bash)"; eval "$(pyenv virtualenv-init -)"
n=$1; shift
cd "$1"; _pyenv_virtualenv_hook
for ((i = 0; i < n; i++)); do
  for d; do
    cd "$d"
    t0=$EPOCHREALTIME; _pyenv_virtualenv_hook; t1=$EPOCHREALTIME
    echo $(( ${t1/./} - ${t0/./} ))
  done
done'

run_prompt() { # <label> <hooks: ""|noop> <dirs...>
  local label="$1" hooks="$2" r v per root
  shift 2
  for v in "${VARIANTS[@]}"; do
    root="$W/roots/$v-venv"
    rm -rf "$root/pyenv.d/version-name"
    if [ -n "$hooks" ]; then
      mkdir -p "$root/pyenv.d/version-name"
      : > "$root/pyenv.d/version-name/noop.bash"
    fi
  done
  per=$(( N_PROMPT / 5 ))
  for ((r = 0; r < 5; r++)); do
    for v in "${VARIANTS[@]}"; do
      env -i $(env_for "$v" venv) "$DRIVER_BASH" --norc --noprofile -c "$prompt_script" _ "$per" "$@" \
        | while read -r us; do printf '%s\t%s\t%s\n' "$label" "$v" "$us"; done >> "$RAW"
    done
  done
  for v in "${VARIANTS[@]}"; do
    count_procs "$label" "$v" env -i $(env_for "$v" venv) "$DRIVER_BASH" --norc --noprofile -c "$prompt_script" _ 1 "$@"
    # minus the setup (init + first hook) for the count
    count_procs "$label.setup" "$v" env -i $(env_for "$v" venv) "$DRIVER_BASH" --norc --noprofile -c "$prompt_script" _ 0 "$@"
  done
  for v in "${VARIANTS[@]}"; do rm -rf "$W/roots/$v-venv/pyenv.d/version-name"; done
}

# ── main ──────────────────────────────────────────────────────────────
: > "$OUT/counts.tsv"
setup_proj
for v in "${VARIANTS[@]}"; do
  setup_root "$v" core
  setup_root "$v" venv
done

{
  echo "date: $(date -u +%FT%TZ)"
  echo "host: $(uname -srm)"
  echo "cpu: $(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- || sysctl -n machdep.cpu.brand_string 2>/dev/null)"
  echo "driver bash: $BASH_VERSION"
  echo "script bash: $(env PATH="$BASE_PATH" bash -c 'echo $BASH_VERSION')"
  echo "fixture: make-fixture.sh $FIXTURE_FLAG; versions dirs: $(ls "$W/roots/master-core/versions" | wc -l | tr -d ' '), shims: $(ls "$W/roots/master-core/shims" | wc -l | tr -d ' ')"
  echo "N_SHIM=$N_SHIM N_INIT=$N_INIT N_PROMPT=$N_PROMPT"
} > "$OUT/env.txt"

run_shim shim.global      core "$PROJ/none"        ""
run_shim shim.local       core "$PROJ/local/a/b/c/d" ""
run_shim shim.prefix      core "$PROJ/none"        "PYENV_VERSION=3.12"
run_shim shim.system      core "$PROJ/none"        "PYENV_VERSION=system"
run_shim shim.venv        venv "$PROJ/venv"        ""
run_init init             core ""
run_init init.virtualenv  venv 1
run_prompt prompt.cd        ""   "$PROJ/venv" "$PROJ/plain"
run_prompt prompt.cd-venvs  ""   "$PROJ/venv" "$PROJ/venv2"
run_prompt prompt.nocache   noop "$PROJ/venv"

{
  printf 'scenario\tvariant\tn\tmedian_ms\tmean_ms\tp10_ms\tp90_ms\n'
  for s in $(cut -f1 "$RAW" | awk '!seen[$0]++'); do
    for v in "${VARIANTS[@]}"; do
      printf '%s\t%s\t%s\n' "$s" "$v" "$(awk -F'\t' -v s="$s" -v v="$v" '$1==s && $2==v {print $3}' "$RAW" | stats)"
    done
  done
} > "$OUT/summary.tsv"
cat "$OUT/env.txt"
column -t -s $'\t' "$OUT/summary.tsv"
echo
column -t -s $'\t' "$OUT/counts.tsv"
