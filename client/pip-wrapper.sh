#!/usr/bin/env bash
# pip still chooses versions. PkgRelay supplies the transport cache only.

[[ -n "${BASH_VERSION:-}" ]] || return 0
_pkgrelay_wrapper_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
_pkgrelay_client_dir="${PKGRELAY_CLIENT_DIR:-${_pkgrelay_wrapper_dir}}"
[[ -r "${_pkgrelay_client_dir}/client.conf" ]] && source "${_pkgrelay_client_dir}/client.conf"
: "${PKGRELAY_URL:=http://127.0.0.1:45612}"
: "${PKGRELAY_CLIENT_ID:=}"
_pkgrelay_route_base="${PKGRELAY_URL%/}"
if [[ "${PKGRELAY_CLIENT_ID}" =~ ^[a-f0-9]{32}$ ]]; then
  _pkgrelay_route_base+="/client/${PKGRELAY_CLIENT_ID}"
fi
[[ -r "${_pkgrelay_client_dir}/update-check.sh" ]] && source "${_pkgrelay_client_dir}/update-check.sh"

_pkgrelay_rewrite_pypi_url() {
  local requested_url="${1%/}" token
  [[ "${requested_url}" == "${PKGRELAY_URL%/}"/* ]] && { printf '%s' "${requested_url}"; return; }
  case "${requested_url}" in
    http://*|https://*)
      token=$(printf '%s' "${requested_url}" | base64 | tr '+/' '-_' | tr -d '=\n')
      printf '%s/get/pypi/external/%s/simple' "${_pkgrelay_route_base}" "${token}"
      ;;
    *) printf '%s' "${requested_url}" ;;
  esac
}

_pkgrelay_pip() {
  local -a executable=("$1"); shift
  if [[ "${1:-}" == -m && "${2:-}" == pip ]]; then
    executable+=(-m pip)
    shift 2
  fi
  if declare -F _pkgrelay_check_client_update >/dev/null; then
    _pkgrelay_check_client_update || return $?
  fi
  local rewritten=() argument next_url replacement has_index=0 subcommand="${1:-}"
  while (($#)); do
    argument="$1"; shift
    case "${argument}" in
      --index-url|--extra-index-url|-i)
        (($#)) || { echo "${argument} requires a URL" >&2; return 2; }
        next_url="$1"; shift; replacement=$(_pkgrelay_rewrite_pypi_url "${next_url}")
        rewritten+=("${argument}" "${replacement}"); [[ "${argument}" != "--extra-index-url" ]] && has_index=1
        ;;
      --index-url=*|--extra-index-url=*)
        next_url="${argument#*=}"; replacement=$(_pkgrelay_rewrite_pypi_url "${next_url}")
        rewritten+=("${argument%%=*}=${replacement}"); [[ "${argument}" == --index-url=* ]] && has_index=1
        ;;
      -ihttp://*|-ihttps://*)
        replacement=$(_pkgrelay_rewrite_pypi_url "${argument:2}"); rewritten+=("-i${replacement}"); has_index=1
        ;;
      *) rewritten+=("${argument}") ;;
    esac
  done
  case "${subcommand}" in
    install|download|wheel)
      [[ "${has_index}" == 1 ]] || rewritten+=(--index-url "${_pkgrelay_route_base}/get/pypi/pypi/simple")
      rewritten+=(--no-cache-dir)
      ;;
  esac
  if [[ "${PKGRELAY_URL}" == http://* ]]; then
    local cache_host="${PKGRELAY_URL#http://}"; cache_host="${cache_host%%/*}"; cache_host="${cache_host%%:*}"
    rewritten+=(--trusted-host "${cache_host}")
  fi
  command "${executable[@]}" "${rewritten[@]}"
}

pip() { _pkgrelay_pip pip "$@"; }
pip3() { _pkgrelay_pip pip3 "$@"; }

_pkgrelay_python() {
  local executable="$1"; shift
  if [[ "${1:-}" == -m && "${2:-}" == pip ]]; then
    _pkgrelay_pip "$executable" "$@"
  else
    command "$executable" "$@"
  fi
}

if ! declare -F python >/dev/null; then
  function python { _pkgrelay_python python "$@"; }
fi
if ! declare -F python3 >/dev/null; then
  function python3 { _pkgrelay_python python3 "$@"; }
fi

_pkgrelay_uv_is_network_command() {
  local command="" operation="" argument
  for argument in "$@"; do
    if [[ -z "$command" ]]; then
      case "$argument" in
        pip|tool) command="$argument" ;;
        sync|run|lock|add|remove|export) return 0 ;;
      esac
    elif [[ "$command" == pip || "$command" == tool ]]; then
      operation="$argument"
      break
    fi
  done
  case "$command" in
    pip) [[ "$operation" == install || "$operation" == sync || "$operation" == compile ]] ;;
    sync|run|lock|add|remove|export) return 0 ;;
    tool) [[ "$operation" == install || "$operation" == run || "$operation" == upgrade ]] ;;
    *) return 1 ;;
  esac
}

function uv {
  local -a rewritten=() argument next_url replacement
  local offline="${UV_OFFLINE:-}" has_index=0 network=0 pending_index=0
  _pkgrelay_uv_is_network_command "${1:-}" "${2:-}" && network=1
  for argument in "$@"; do
    if [[ "$pending_index" == 1 ]]; then
      replacement=$(_pkgrelay_rewrite_pypi_url "$argument")
      rewritten+=("$replacement")
      pending_index=0
      continue
    fi
    case "$argument" in
      --offline) offline=true; rewritten+=("$argument") ;;
      --no-index) has_index=1; rewritten+=("$argument") ;;
      --default-index|--index-url|-i)
        has_index=1; pending_index=1; rewritten+=("$argument") ;;
      --default-index=*|--index-url=*)
        has_index=1
        next_url="${argument#*=}"
        replacement=$(_pkgrelay_rewrite_pypi_url "$next_url")
        rewritten+=("${argument%%=*}=${replacement}")
        ;;
      *) rewritten+=("$argument") ;;
    esac
  done
  if [[ "$offline" != true && "$offline" != 1 && "$network" == 1 ]] && declare -F _pkgrelay_check_client_update >/dev/null; then
    _pkgrelay_check_client_update || return $?
  fi
  if [[ "$offline" != true && "$offline" != 1 && "$network" == 1 && "$has_index" == 0 ]]; then
    UV_DEFAULT_INDEX="${_pkgrelay_route_base}/get/pypi/pypi/simple" command uv "${rewritten[@]}"
  else
    command uv "${rewritten[@]}"
  fi
}

pkgrelay-uv() { uv "$@"; }
