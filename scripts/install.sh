#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -d "${SCRIPT_DIR}/compose" ]; then
  REPO_ROOT="${SCRIPT_DIR}"
elif [ -d "${SCRIPT_DIR}/../compose" ]; then
  REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
else
  echo "Error: kon de map 'compose' niet vinden vanuit ${SCRIPT_DIR}." >&2
  exit 1
fi

ENV_FILE="${REPO_ROOT}/.env"
EXAMPLE_ENV="${REPO_ROOT}/.env.example"
RUNTIME_DIR="${RUNTIME_DIR:-${HOME}/print-hub-kit-runtime}"

load_env_file() {
  env_path=$1
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    case "$line" in
      ''|\#*) continue ;;
    esac
    case "$line" in
      *=*)
        key=${line%%=*}
        val=${line#*=}
        case "$val" in
          \"*\")
            val=${val#\"}
            val=${val%\"}
            ;;
          \'*\')
            val=${val#\'}
            val=${val%\'}
            ;;
        esac
        printf -v "$key" '%s' "$val"
        export "${key?}"
        ;;
    esac
  done < "$env_path"
}

log_step() {
  echo ""
  echo "=========================================="
  echo "$1"
  echo "=========================================="
}

install_docker_if_needed() {
  log_step "Step 1/5: Checking / installing Docker"

  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    echo "Docker and Docker Compose v2 are already installed."
    return
  fi

  if ! command -v curl >/dev/null 2>&1; then
    echo "Installing curl and ca-certificates..."
    if command -v apt-get >/dev/null 2>&1; then
      sudo apt-get update && sudo apt-get install -y curl ca-certificates
    else
      echo "Error: 'curl' is missing and no supported package manager was found." >&2
      exit 1
    fi
  fi

  echo "Installing Docker via the official get.docker.com script..."
  curl -fsSL https://get.docker.com | sudo sh

  if command -v systemctl >/dev/null 2>&1; then
    sudo systemctl enable --now docker || true
  fi

  if [ -n "${USER:-}" ] && id -nG "${USER}" | grep -qvE '\bdocker\b'; then
    sudo usermod -aG docker "${USER}" || true
    echo "Notice: user '${USER}' was added to the 'docker' group. Re-login if running docker without sudo requires it."
  fi

  if ! sudo docker compose version >/dev/null 2>&1; then
    echo "Error: Docker Compose v2 could not be verified." >&2
    exit 1
  fi
}

init_env_file() {
  local env_file="$1"
  local example_env="$2"
  if [ ! -f "${env_file}" ]; then
    if [ ! -f "${example_env}" ]; then
      echo "Error: ${example_env} ontbreekt; kan .env niet aanmaken." >&2
      exit 1
    fi
    cp "${example_env}" "${env_file}"
  fi
}

slugify_printer_name() {
  local raw="$1"
  printf '%s' "$raw" \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

build_printer_cors_origin() {
  local raw_url="$1"
  local web_port="$2"
  local trimmed host_part origin
  trimmed="$(printf '%s' "${raw_url}" | xargs)"
  [ -z "${trimmed}" ] && return 0

  if [[ "${trimmed}" == http://* ]] || [[ "${trimmed}" == https://* ]]; then
    origin="${trimmed%/}"
    host_part="${origin#*://}"
    host_part="${host_part%%/*}"
    if [[ "${host_part}" != *:* ]] && [ -n "${web_port}" ]; then
      origin="${origin}:${web_port}"
    fi
  else
    host_part="${trimmed%/}"
    host_part="${host_part%%/*}"
    if [[ "${host_part}" == *:* ]]; then
      origin="http://${host_part}"
    elif [ -n "${web_port}" ]; then
      origin="http://${host_part}:${web_port}"
    else
      origin="http://${host_part}"
    fi
  fi
  printf '%s' "${origin}"
}

append_cors_origin() {
  local existing_list="$1"
  local new_origin="$2"
  [ -z "${new_origin}" ] && { printf '%s' "${existing_list}"; return 0; }

  local item existing_item already_present="false"
  IFS=',' read -ra existing_items <<< "${existing_list}"
  for existing_item in "${existing_items[@]}"; do
    trimmed_existing="$(printf '%s' "${existing_item}" | xargs)"
    if [ "${trimmed_existing}" = "${new_origin}" ]; then
      already_present="true"
      break
    fi
  done

  if [ "${already_present}" = "true" ]; then
    printf '%s' "${existing_list}"
  elif [ -n "${existing_list}" ]; then
    printf '%s,%s' "${existing_list}" "${new_origin}"
  else
    printf '%s' "${new_origin}"
  fi
}

compose_project_name() {
  local compose_file="$1"
  local base
  base="$(basename "${compose_file}")"
  printf '%s' "${base%.*}"
}

run_compose() {
  local compose_file="$1"
  local project_name
  project_name="$(compose_project_name "${compose_file}")"
  if docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    docker compose -p "${project_name}" --env-file "${RUNTIME_DIR}/.env" -f "${compose_file}" up -d
  else
    sudo docker compose -p "${project_name}" --env-file "${RUNTIME_DIR}/.env" -f "${compose_file}" up -d
  fi
}

validate_compose() {
  local compose_file="$1"
  local project_name
  project_name="$(compose_project_name "${compose_file}")"
  if docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    docker compose -p "${project_name}" --env-file "${RUNTIME_DIR}/.env" -f "${compose_file}" config --quiet
  else
    sudo docker compose -p "${project_name}" --env-file "${RUNTIME_DIR}/.env" -f "${compose_file}" config --quiet
  fi
}

run_compose_with_env() {
  local compose_file="$1"
  local env_file="$2"
  local project_name="$3"
  if docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    docker compose -p "${project_name}" --env-file "${env_file}" -f "${compose_file}" up -d
  else
    sudo docker compose -p "${project_name}" --env-file "${env_file}" -f "${compose_file}" up -d
  fi
}

validate_compose_with_env() {
  local compose_file="$1"
  local env_file="$2"
  local project_name="$3"
  if docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    docker compose -p "${project_name}" --env-file "${env_file}" -f "${compose_file}" config --quiet
  else
    sudo docker compose -p "${project_name}" --env-file "${env_file}" -f "${compose_file}" config --quiet
  fi
}

upsert_env() {
  local key="$1"
  local val="$2"
  local file="$3"
  python3 - "$key" "$val" "$file" << 'PY'
import pathlib, sys

key, val, file_path = sys.argv[1], sys.argv[2], sys.argv[3]
p = pathlib.Path(file_path)
lines = p.read_text(encoding="utf-8").splitlines() if p.exists() else []
out = []
replaced = False
for line in lines:
    if line.startswith(f"{key}="):
        out.append(f"{key}={val}")
        replaced = True
    else:
        out.append(line)
if not replaced:
    inserted = False
    if key.startswith("OCTOEVERYWHERE_"):
        last_oe_idx = -1
        section4_idx = -1
        for idx, line in enumerate(out):
            if line.startswith("# 4. OctoEverywhere"):
                section4_idx = idx
            if line.startswith("OCTOEVERYWHERE_"):
                last_oe_idx = idx
        if last_oe_idx != -1:
            out.insert(last_oe_idx + 1, f"{key}={val}")
            inserted = True
        elif section4_idx != -1:
            out.insert(section4_idx + 1, f"{key}={val}")
            inserted = True
    if not inserted:
        out.append(f"{key}={val}")
p.write_text("\n".join(out) + ("\n" if out else ""), encoding="utf-8")
PY
}

prompt_default() {
  local prompt_text="$1"
  local current_val="$2"
  local input_val=""
  if [ -n "${current_val}" ]; then
    read -r -p "${prompt_text} [${current_val}]: " input_val
    printf '%s' "${input_val:-${current_val}}"
  else
    read -r -p "${prompt_text}: " input_val
    printf '%s' "${input_val}"
  fi
}

install_docker_if_needed

mkdir -p "${RUNTIME_DIR}" "${RUNTIME_DIR}/printers"
init_env_file "${ENV_FILE}" "${EXAMPLE_ENV}"
chmod 600 "${ENV_FILE}"

set -a
# shellcheck disable=SC1090
load_env_file "${ENV_FILE}"
set +a

ADD_PRINTER_ONLY="false"
if [ "${ADD_PRINTER:-0}" = "1" ]; then
  ADD_PRINTER_ONLY="true"
elif [ -d "${RUNTIME_DIR}/printers" ] && [ -n "$(ls -A "${RUNTIME_DIR}/printers" 2>/dev/null)" ]; then
  read -r -p "Add a new printer only (keep central hub and existing printers untouched)? [y/N]: " ADD_PRINTER_CHOICE
  if [[ "${ADD_PRINTER_CHOICE:-n}" =~ ^[yYjJ]$ ]]; then
    ADD_PRINTER_ONLY="true"
  fi
fi

if [ "${ADD_PRINTER_ONLY}" = "false" ]; then
  log_step "Step 2/5: Configuring and installing Spoolman"
  TZ_INPUT="$(prompt_default "Enter your timezone (e.g., Europe/Amsterdam)" "${TZ:-Europe/Amsterdam}")"
  SPOOLMAN_PORT_INPUT="$(prompt_default "Host port for Spoolman" "${SPOOLMAN_PORT:-7912}")"

  echo "Enter one or more printer IPs or Fluidd/Mainsail/OrcaSlicer addresses for CORS."
  echo "Example: 192.168.20.47:4408 or 192.168.20.47:4408,192.168.20.48:4408"
  PRINTER_INPUT="$(prompt_default "Printer IP(:port), comma-separated" "")"

  CORS_LIST=""
  if [ -n "${PRINTER_INPUT}" ]; then
    IFS=',' read -ra RAW_ITEMS <<< "${PRINTER_INPUT}"
    for item in "${RAW_ITEMS[@]}"; do
      trimmed="$(echo "${item}" | xargs)"
      [ -z "${trimmed}" ] && continue
      if [[ "${trimmed}" == http://* ]] || [[ "${trimmed}" == https://* ]]; then
        origin="${trimmed%/}"
      else
        origin="http://${trimmed%/}"
      fi
      CORS_LIST="$(append_cors_origin "${CORS_LIST}" "${origin}")"
    done
  elif [ -n "${SPOOLMAN_CORS_ORIGIN:-}" ]; then
    CORS_LIST="${SPOOLMAN_CORS_ORIGIN}"
  fi

  upsert_env "TZ" "${TZ_INPUT}" "${ENV_FILE}"
  upsert_env "SPOOLMAN_PORT" "${SPOOLMAN_PORT_INPUT}" "${ENV_FILE}"
  upsert_env "SPOOLMAN_CORS_ORIGIN" "${CORS_LIST}" "${ENV_FILE}"

  cp "${REPO_ROOT}/compose/spoolman.yml" "${RUNTIME_DIR}/spoolman.yml"
  cp "${ENV_FILE}" "${RUNTIME_DIR}/.env"
  chmod 600 "${RUNTIME_DIR}/.env"

  validate_compose "${RUNTIME_DIR}/spoolman.yml"
  run_compose "${RUNTIME_DIR}/spoolman.yml"
  echo "Spoolman is running on port ${SPOOLMAN_PORT_INPUT}."

  log_step "Step 3/5: Configuring and installing Diun"
  DISCORD_WEBHOOK_INPUT="$(prompt_default "Enter your Discord webhook URL for Diun" "${DIUN_NOTIF_DISCORD_WEBHOOKURL:-}")"
  upsert_env "DIUN_NOTIF_DISCORD_WEBHOOKURL" "${DISCORD_WEBHOOK_INPUT}" "${ENV_FILE}"

  cp "${REPO_ROOT}/compose/diun.yml" "${RUNTIME_DIR}/diun.yml"
  cp "${ENV_FILE}" "${RUNTIME_DIR}/.env"
  chmod 600 "${RUNTIME_DIR}/.env"

  validate_compose "${RUNTIME_DIR}/diun.yml"
  if [ -n "${DISCORD_WEBHOOK_INPUT}" ]; then
    run_compose "${RUNTIME_DIR}/diun.yml"
    echo "Diun started with Discord webhook configured."
  else
    echo "No Discord webhook URL provided; Diun compose file placed in ${RUNTIME_DIR}/diun.yml."
  fi
else
  TZ_INPUT="${TZ:-Europe/Amsterdam}"
  cp "${ENV_FILE}" "${RUNTIME_DIR}/.env"
  chmod 600 "${RUNTIME_DIR}/.env"
  echo "Keeping central hub services (Spoolman/Diun) and existing printers untouched."
fi

RAW_PRINTER_NAME="$(prompt_default "Printer name or slug (e.g., k1c-2025 or ender3-v2-neo)" "${PRINTER_SLUG:-}")"
PRINTER_SLUG_VAL="$(slugify_printer_name "${RAW_PRINTER_NAME}")"
if [ -z "${PRINTER_SLUG_VAL}" ]; then
  echo "Error: printer name/slug cannot be empty." >&2
  exit 1
fi

PRINTER_DIR="${RUNTIME_DIR}/printers/${PRINTER_SLUG_VAL}"
PRINTER_ENV_FILE="${PRINTER_DIR}/.env"
mkdir -p "${PRINTER_DIR}"
touch "${PRINTER_ENV_FILE}"
chmod 600 "${PRINTER_ENV_FILE}"

# Reset printer-scoped variables before loading printer-specific .env
OCTOEVERYWHERE_IMAGE=""
OCTOEVERYWHERE_TOKEN=""
OCTOEVERYWHERE_PRINTER_URL=""
# shellcheck disable=SC2034
OCTOEVERYWHERE_PRINTER_IP=""
OCTOEVERYWHERE_MOONRAKER_PORT=""
OCTOEVERYWHERE_WEBSERVER_PORT=""
MOBILERAKER_IMAGE=""
MOBILERAKER_MOONRAKER_URL=""
MOBILERAKER_MOONRAKER_API_KEY=""
MOBILERAKER_TELEGRAM_BOT_TOKEN=""
MOBILERAKER_TELEGRAM_CHAT_IDS=""
MOBILERAKER_DISCORD_WEBHOOK_URL=""

set -a
# shellcheck disable=SC1090
load_env_file "${PRINTER_ENV_FILE}"
set +a

OE_CONTAINER_NAME_VAL="octoeverywhere-${PRINTER_SLUG_VAL}"
MR_CONTAINER_NAME_VAL="mobileraker-${PRINTER_SLUG_VAL}"

log_step "Step 4/5: Configuring OctoEverywhere (${PRINTER_SLUG_VAL})"
OE_IMAGE_INPUT="$(prompt_default "OctoEverywhere Docker image" "${OCTOEVERYWHERE_IMAGE:-octoeverywhere/octoeverywhere:latest}")"
OE_TOKEN_INPUT="$(prompt_default "Enter your OctoEverywhere token/key" "${OCTOEVERYWHERE_TOKEN:-}")"
OE_URL_INPUT="$(prompt_default "Enter your printer/host URL for OctoEverywhere (e.g., http://192.168.20.47)" "${OCTOEVERYWHERE_PRINTER_URL:-}")"
OE_MOONRAKER_PORT_INPUT="$(prompt_default "Enter Moonraker port for OctoEverywhere" "${OCTOEVERYWHERE_MOONRAKER_PORT:-7125}")"
OE_WEBSERVER_PORT_INPUT="$(prompt_default "Enter Fluidd/Mainsail webserver port for OctoEverywhere" "${OCTOEVERYWHERE_WEBSERVER_PORT:-4408}")"

OE_IP_INPUT="$(printf '%s' "${OE_URL_INPUT}" | sed -E 's#^[a-zA-Z]+://##; s#/.*$##; s#:[0-9]+$##')"
OE_MOONRAKER_PORT_VAL="${OE_MOONRAKER_PORT_INPUT:-7125}"
OE_WEBSERVER_PORT_VAL="${OE_WEBSERVER_PORT_INPUT:-4408}"

upsert_env "TZ" "${TZ_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "PRINTER_SLUG" "${PRINTER_SLUG_VAL}" "${PRINTER_ENV_FILE}"
upsert_env "OCTOEVERYWHERE_CONTAINER_NAME" "${OE_CONTAINER_NAME_VAL}" "${PRINTER_ENV_FILE}"
upsert_env "OCTOEVERYWHERE_IMAGE" "${OE_IMAGE_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "OCTOEVERYWHERE_TOKEN" "${OE_TOKEN_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "OCTOEVERYWHERE_PRINTER_URL" "${OE_URL_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "OCTOEVERYWHERE_PRINTER_IP" "${OE_IP_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "OCTOEVERYWHERE_MOONRAKER_PORT" "${OE_MOONRAKER_PORT_VAL}" "${PRINTER_ENV_FILE}"
upsert_env "OCTOEVERYWHERE_WEBSERVER_PORT" "${OE_WEBSERVER_PORT_VAL}" "${PRINTER_ENV_FILE}"

cp "${REPO_ROOT}/compose/octoeverywhere.yml" "${PRINTER_DIR}/octoeverywhere.yml"

validate_compose_with_env "${PRINTER_DIR}/octoeverywhere.yml" "${PRINTER_ENV_FILE}" "octoeverywhere-${PRINTER_SLUG_VAL}"
START_OE="false"
if [ -n "${OE_TOKEN_INPUT}" ] || [ -n "${OE_URL_INPUT}" ]; then
  read -r -p "Start OctoEverywhere container (${OE_CONTAINER_NAME_VAL}) now? [y/N]: " START_OE_CHOICE
  if [[ "${START_OE_CHOICE:-n}" =~ ^[yYjJ]$ ]]; then
    run_compose_with_env "${PRINTER_DIR}/octoeverywhere.yml" "${PRINTER_ENV_FILE}" "octoeverywhere-${PRINTER_SLUG_VAL}"
    START_OE="true"
    echo "OctoEverywhere (${OE_CONTAINER_NAME_VAL}) started."
  fi
else
  echo "OctoEverywhere settings saved to ${PRINTER_ENV_FILE} (not started yet)."
fi

log_step "Step 5/5: Configuring Mobileraker Companion (${PRINTER_SLUG_VAL})"
MR_IMAGE_INPUT="$(prompt_default "Mobileraker Companion Docker image" "${MOBILERAKER_IMAGE:-ghcr.io/clon1998/mobileraker_companion:latest}")"
MR_MOONRAKER_URL_INPUT="$(prompt_default "Enter your Moonraker URL (e.g., http://192.168.20.47:7125)" "${MOBILERAKER_MOONRAKER_URL:-}")"
MR_API_KEY_INPUT="$(prompt_default "Enter your Moonraker API key (optional, leave blank if unused)" "${MOBILERAKER_MOONRAKER_API_KEY:-}")"
MR_TG_TOKEN_INPUT="$(prompt_default "Enter your Telegram bot token (optional, leave blank if unused)" "${MOBILERAKER_TELEGRAM_BOT_TOKEN:-}")"
MR_TG_CHATS_INPUT="$(prompt_default "Enter your Telegram chat ID(s), comma-separated (optional)" "${MOBILERAKER_TELEGRAM_CHAT_IDS:-}")"
MR_DISCORD_URL_INPUT="$(prompt_default "Enter your Discord webhook URL for Mobileraker (optional)" "${MOBILERAKER_DISCORD_WEBHOOK_URL:-}")"

upsert_env "TZ" "${TZ_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "PRINTER_SLUG" "${PRINTER_SLUG_VAL}" "${PRINTER_ENV_FILE}"
upsert_env "MOBILERAKER_CONTAINER_NAME" "${MR_CONTAINER_NAME_VAL}" "${PRINTER_ENV_FILE}"
upsert_env "MOBILERAKER_IMAGE" "${MR_IMAGE_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "MOBILERAKER_MOONRAKER_URL" "${MR_MOONRAKER_URL_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "MOBILERAKER_MOONRAKER_API_KEY" "${MR_API_KEY_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "MOBILERAKER_TELEGRAM_BOT_TOKEN" "${MR_TG_TOKEN_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "MOBILERAKER_TELEGRAM_CHAT_IDS" "${MR_TG_CHATS_INPUT}" "${PRINTER_ENV_FILE}"
upsert_env "MOBILERAKER_DISCORD_WEBHOOK_URL" "${MR_DISCORD_URL_INPUT}" "${PRINTER_ENV_FILE}"

cp "${REPO_ROOT}/compose/mobileraker.yml" "${PRINTER_DIR}/mobileraker.yml"

validate_compose_with_env "${PRINTER_DIR}/mobileraker.yml" "${PRINTER_ENV_FILE}" "mobileraker-${PRINTER_SLUG_VAL}"
if [ -n "${MR_MOONRAKER_URL_INPUT}" ]; then
  read -r -p "Start Mobileraker Companion container (${MR_CONTAINER_NAME_VAL}) now? [y/N]: " START_MR
  if [[ "${START_MR:-n}" =~ ^[yYjJ]$ ]]; then
    run_compose_with_env "${PRINTER_DIR}/mobileraker.yml" "${PRINTER_ENV_FILE}" "mobileraker-${PRINTER_SLUG_VAL}"
    echo "Mobileraker Companion (${MR_CONTAINER_NAME_VAL}) started."
  fi
else
  echo "Mobileraker settings saved to ${PRINTER_ENV_FILE} (not started yet)."
fi

SUGGESTED_CORS_ORIGIN="$(build_printer_cors_origin "${OE_URL_INPUT:-${MR_MOONRAKER_URL_INPUT:-}}" "${OE_WEBSERVER_PORT_VAL:-}")"
if [ -n "${SUGGESTED_CORS_ORIGIN}" ]; then
  read -r -p "Add '${SUGGESTED_CORS_ORIGIN}' to Spoolman CORS origins and restart Spoolman? [y/N]: " ADD_SPOOLMAN_CORS
  if [[ "${ADD_SPOOLMAN_CORS:-n}" =~ ^[yYjJ]$ ]]; then
    UPDATED_CORS="$(append_cors_origin "${SPOOLMAN_CORS_ORIGIN:-}" "${SUGGESTED_CORS_ORIGIN}")"
    upsert_env "SPOOLMAN_CORS_ORIGIN" "${UPDATED_CORS}" "${ENV_FILE}"
    cp "${REPO_ROOT}/compose/spoolman.yml" "${RUNTIME_DIR}/spoolman.yml"
    cp "${ENV_FILE}" "${RUNTIME_DIR}/.env"
    chmod 600 "${RUNTIME_DIR}/.env"
    SPOOLMAN_CORS_ORIGIN="${UPDATED_CORS}"
    export SPOOLMAN_CORS_ORIGIN
    if [ -f "${RUNTIME_DIR}/spoolman.yml" ]; then
      validate_compose "${RUNTIME_DIR}/spoolman.yml"
      run_compose "${RUNTIME_DIR}/spoolman.yml"
      echo "Updated SPOOLMAN_CORS_ORIGIN to '${UPDATED_CORS}' and restarted Spoolman."
    fi
  fi
fi

echo ""
echo "Installation and setup complete. Central runtime: ${RUNTIME_DIR} | Printer folder: ${PRINTER_DIR}"

# Show the OctoEverywhere pairing link only when its container was started.
if [ "${START_OE}" = "true" ]; then
  for _ in $(seq 1 15); do
    if docker info >/dev/null 2>&1; then
      link="$(docker logs "${OE_CONTAINER_NAME_VAL}" 2>/dev/null | grep -oE 'https://octoeverywhere\.com/[^[:space:]]+' | head -n 1 | tr -d '>' || true)"
    else
      link="$(sudo docker logs "${OE_CONTAINER_NAME_VAL}" 2>/dev/null | grep -oE 'https://octoeverywhere\.com/[^[:space:]]+' | head -n 1 | tr -d '>' || true)"
    fi

    if [ -n "${link}" ]; then
      echo ""
      echo "Pair OctoEverywhere in your browser: ${link}"
      echo ""
      break
    fi
    sleep 1
  done
fi
