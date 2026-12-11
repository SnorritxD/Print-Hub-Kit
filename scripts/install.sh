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
  curl -fsSL https://get.docker.com | sh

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

mkdir -p "${RUNTIME_DIR}"
init_env_file "${ENV_FILE}" "${EXAMPLE_ENV}"
chmod 600 "${ENV_FILE}"

set -a
# shellcheck disable=SC1090
load_env_file "${ENV_FILE}"
set +a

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
    if [ -z "${CORS_LIST}" ]; then
      CORS_LIST="${origin}"
    else
      CORS_LIST="${CORS_LIST},${origin}"
    fi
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

log_step "Step 4/5: Configuring OctoEverywhere"
OE_IMAGE_INPUT="$(prompt_default "OctoEverywhere Docker image" "${OCTOEVERYWHERE_IMAGE:-octoeverywhere/octoeverywhere:latest}")"
OE_TOKEN_INPUT="$(prompt_default "Enter your OctoEverywhere token/key" "${OCTOEVERYWHERE_TOKEN:-}")"
OE_URL_INPUT="$(prompt_default "Enter your printer/host URL for OctoEverywhere (e.g., http://192.168.20.47)" "${OCTOEVERYWHERE_PRINTER_URL:-}")"
OE_MOONRAKER_PORT_INPUT="$(prompt_default "Enter Moonraker port for OctoEverywhere" "${OCTOEVERYWHERE_MOONRAKER_PORT:-7125}")"
OE_WEBSERVER_PORT_INPUT="$(prompt_default "Enter Fluidd/Mainsail webserver port for OctoEverywhere" "${OCTOEVERYWHERE_WEBSERVER_PORT:-4408}")"

OE_IP_INPUT="$(printf '%s' "${OE_URL_INPUT}" | sed -E 's#^[a-zA-Z]+://##; s#/.*$##; s#:[0-9]+$##')"
OE_MOONRAKER_PORT_VAL="${OE_MOONRAKER_PORT_INPUT:-7125}"
OE_WEBSERVER_PORT_VAL="${OE_WEBSERVER_PORT_INPUT:-4408}"

upsert_env "OCTOEVERYWHERE_IMAGE" "${OE_IMAGE_INPUT}" "${ENV_FILE}"
upsert_env "OCTOEVERYWHERE_TOKEN" "${OE_TOKEN_INPUT}" "${ENV_FILE}"
upsert_env "OCTOEVERYWHERE_PRINTER_URL" "${OE_URL_INPUT}" "${ENV_FILE}"
upsert_env "OCTOEVERYWHERE_PRINTER_IP" "${OE_IP_INPUT}" "${ENV_FILE}"
upsert_env "OCTOEVERYWHERE_MOONRAKER_PORT" "${OE_MOONRAKER_PORT_VAL}" "${ENV_FILE}"
upsert_env "OCTOEVERYWHERE_WEBSERVER_PORT" "${OE_WEBSERVER_PORT_VAL}" "${ENV_FILE}"

cp "${REPO_ROOT}/compose/octoeverywhere.yml" "${RUNTIME_DIR}/octoeverywhere.yml"
cp "${ENV_FILE}" "${RUNTIME_DIR}/.env"
chmod 600 "${RUNTIME_DIR}/.env"

validate_compose "${RUNTIME_DIR}/octoeverywhere.yml"
if [ -n "${OE_TOKEN_INPUT}" ] || [ -n "${OE_URL_INPUT}" ]; then
  read -r -p "Start OctoEverywhere container now? [y/N]: " START_OE
  if [[ "${START_OE:-n}" =~ ^[yYjJ]$ ]]; then
    run_compose "${RUNTIME_DIR}/octoeverywhere.yml"
    echo "OctoEverywhere started."
  fi
else
  echo "OctoEverywhere settings saved to .env (not started yet)."
fi

log_step "Step 5/5: Configuring Mobileraker Companion"
MR_IMAGE_INPUT="$(prompt_default "Mobileraker Companion Docker image" "${MOBILERAKER_IMAGE:-ghcr.io/clon1998/mobileraker_companion:latest}")"
MR_MOONRAKER_URL_INPUT="$(prompt_default "Enter your Moonraker URL (e.g., http://192.168.20.47:7125)" "${MOBILERAKER_MOONRAKER_URL:-}")"
MR_API_KEY_INPUT="$(prompt_default "Enter your Moonraker API key (optional, leave blank if unused)" "${MOBILERAKER_MOONRAKER_API_KEY:-}")"
MR_TG_TOKEN_INPUT="$(prompt_default "Enter your Telegram bot token (optional, leave blank if unused)" "${MOBILERAKER_TELEGRAM_BOT_TOKEN:-}")"
MR_TG_CHATS_INPUT="$(prompt_default "Enter your Telegram chat ID(s), comma-separated (optional)" "${MOBILERAKER_TELEGRAM_CHAT_IDS:-}")"
MR_DISCORD_URL_INPUT="$(prompt_default "Enter your Discord webhook URL for Mobileraker (optional)" "${MOBILERAKER_DISCORD_WEBHOOK_URL:-}")"

upsert_env "MOBILERAKER_IMAGE" "${MR_IMAGE_INPUT}" "${ENV_FILE}"
upsert_env "MOBILERAKER_MOONRAKER_URL" "${MR_MOONRAKER_URL_INPUT}" "${ENV_FILE}"
upsert_env "MOBILERAKER_MOONRAKER_API_KEY" "${MR_API_KEY_INPUT}" "${ENV_FILE}"
upsert_env "MOBILERAKER_TELEGRAM_BOT_TOKEN" "${MR_TG_TOKEN_INPUT}" "${ENV_FILE}"
upsert_env "MOBILERAKER_TELEGRAM_CHAT_IDS" "${MR_TG_CHATS_INPUT}" "${ENV_FILE}"
upsert_env "MOBILERAKER_DISCORD_WEBHOOK_URL" "${MR_DISCORD_URL_INPUT}" "${ENV_FILE}"

cp "${REPO_ROOT}/compose/mobileraker.yml" "${RUNTIME_DIR}/mobileraker.yml"
cp "${ENV_FILE}" "${RUNTIME_DIR}/.env"
chmod 600 "${RUNTIME_DIR}/.env"

validate_compose "${RUNTIME_DIR}/mobileraker.yml"
if [ -n "${MR_MOONRAKER_URL_INPUT}" ]; then
  read -r -p "Start Mobileraker Companion container now? [y/N]: " START_MR
  if [[ "${START_MR:-n}" =~ ^[yYjJ]$ ]]; then
    run_compose "${RUNTIME_DIR}/mobileraker.yml"
    echo "Mobileraker Companion started."
  fi
else
  echo "Mobileraker settings saved to .env (not started yet)."
fi

echo ""
echo "Installation and setup complete. Runtime files are in: ${RUNTIME_DIR}"

# Show clean OctoEverywhere pairing link after container startup
for _ in $(seq 1 15); do
  link="$(docker logs octoeverywhere 2>&1 | grep -oE 'https://octoeverywhere\.com/[^[:space:]]+' | head -n 1 | tr -d '>')"
  if [ -n "$link" ]; then
    echo ""
    echo "Pair OctoEverywhere in your browser: $link"
    echo ""
    break
  fi
  sleep 1
done
