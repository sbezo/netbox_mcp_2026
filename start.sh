#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${NETBOX_ENV_FILE:-$ROOT_DIR/.netbox_env}"
SECRET_FILE="$ROOT_DIR/.openwebui_secret"

NETWORK="${NETWORK:-netbox-mcp}"
OPENWEBUI_CONTAINER="${OPENWEBUI_CONTAINER:-open-webui}"
NETBOX_MCP_CONTAINER="${NETBOX_MCP_CONTAINER:-netbox-mcp-server}"

OPENWEBUI_IMAGE="${OPENWEBUI_IMAGE:-ghcr.io/open-webui/open-webui:main}"
NETBOX_MCP_IMAGE="${NETBOX_MCP_IMAGE:-netboxlabs/netbox-mcp-server:latest}"

OPENWEBUI_BIND="${OPENWEBUI_BIND:-127.0.0.1}"
OPENWEBUI_PORT="${OPENWEBUI_PORT:-3000}"
OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://host.docker.internal:11434}"

MCP_URL="http://$NETBOX_MCP_CONTAINER:8000/mcp"

trim_quotes() {
  local value="$1"
  value="${value%$'\r'}"
  value="${value#\"}"
  value="${value%\"}"
  value="${value#\'}"
  value="${value%\'}"
  printf '%s' "$value"
}

get_env_value() {
  local name="$1"
  local line
  line="$(grep -E "^${name}=" "$ENV_FILE" | tail -n 1 || true)"
  if [[ -z "$line" ]]; then
    printf ''
    return
  fi

  trim_quotes "${line#*=}"
}

normalize_netbox_url() {
  local url="$1"
  url="$(trim_quotes "$url")"
  url="${url%/}"

  if [[ "$url" == */api/* ]]; then
    url="${url%%/api/*}"
  elif [[ "$url" == */api ]]; then
    url="${url%/api}"
  fi

  printf '%s/' "$url"
}

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

load_netbox_env() {
  if [[ ! -f "$ENV_FILE" ]]; then
    echo "Missing $ENV_FILE. Copy .netbox_env.example to .netbox_env and edit it." >&2
    exit 1
  fi

  NETBOX_URL="${NETBOX_URL:-$(get_env_value NETBOX_URL)}"
  NETBOX_TOKEN="${NETBOX_TOKEN:-$(get_env_value NETBOX_TOKEN)}"
  NETBOX_TOKEN="${NETBOX_TOKEN#Bearer }"

  if [[ -z "$NETBOX_URL" ]]; then
    NETBOX_URL="$(grep -Eo 'https?://[^[:space:]"]+' "$ENV_FILE" | tail -n 1 || true)"
  fi

  if [[ -z "$NETBOX_TOKEN" ]]; then
    NETBOX_TOKEN="$(grep -Eo 'nbt_[A-Za-z0-9_.-]+' "$ENV_FILE" | tail -n 1 || true)"
    NETBOX_TOKEN="${NETBOX_TOKEN%.}"
  fi

  if [[ -z "$NETBOX_URL" ]]; then
    echo "Could not find NETBOX_URL in $ENV_FILE" >&2
    exit 1
  fi

  if [[ -z "$NETBOX_TOKEN" ]]; then
    echo "Could not find NETBOX_TOKEN in $ENV_FILE" >&2
    exit 1
  fi

  NETBOX_URL="$(normalize_netbox_url "$NETBOX_URL")"
}

get_openwebui_secret() {
  local existing_secret
  existing_secret="$(
    docker inspect "$OPENWEBUI_CONTAINER" \
      --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null \
      | awk -F= '$1 == "WEBUI_SECRET_KEY" {print substr($0, index($0, "=") + 1)}' \
      | tail -n 1
  )"

  if [[ -n "$existing_secret" ]]; then
    printf '%s' "$existing_secret" >"$SECRET_FILE"
    printf '%s' "$existing_secret"
    return
  fi

  if [[ -f "$SECRET_FILE" ]]; then
    tr -d '\r\n' <"$SECRET_FILE"
    return
  fi

  openssl rand -hex 32 | tee "$SECRET_FILE"
}

wait_for_openwebui() {
  local health
  for _ in $(seq 1 60); do
    health="$(docker inspect "$OPENWEBUI_CONTAINER" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' 2>/dev/null || true)"
    if [[ "$health" == "healthy" || "$health" == "running" ]]; then
      if curl -fsS "http://127.0.0.1:$OPENWEBUI_PORT/api/version" >/dev/null 2>&1; then
        return
      fi
    fi
    sleep 2
  done

  echo "OpenWebUI did not become ready in time." >&2
  docker logs --tail 80 "$OPENWEBUI_CONTAINER" >&2 || true
  exit 1
}

configure_openwebui_mcp() {
  docker exec -i "$OPENWEBUI_CONTAINER" python - "$MCP_URL" <<'PY'
import sys

from open_webui.config import TOOL_SERVER_CONNECTIONS

mcp_url = sys.argv[1]

connection = {
    "url": mcp_url,
    "path": "",
    "type": "mcp",
    "auth_type": "none",
    "headers": None,
    "key": "",
    "config": {
        "enable": True,
        "function_name_filter_list": "",
        "access_grants": [
            {"permission": "read", "principal_type": "user", "principal_id": "*"}
        ],
    },
    "info": {
        "id": "netbox",
        "name": "NetBox MCP",
        "description": "Official NetBox Labs MCP server",
    },
}

connections = TOOL_SERVER_CONNECTIONS.value or []
connections = [
    item
    for item in connections
    if not (item.get("type") == "mcp" and item.get("info", {}).get("id") == "netbox")
]
connections.append(connection)

TOOL_SERVER_CONNECTIONS.value = connections
TOOL_SERVER_CONNECTIONS.commit()
print(f"Configured OpenWebUI MCP server: {mcp_url}")
PY
}

require_command docker
require_command curl
require_command openssl
load_netbox_env

WEBUI_SECRET_KEY="$(get_openwebui_secret)"

docker network inspect "$NETWORK" >/dev/null 2>&1 || docker network create "$NETWORK" >/dev/null

docker rm -f "$NETBOX_MCP_CONTAINER" >/dev/null 2>&1 || true
docker run -d \
  --name "$NETBOX_MCP_CONTAINER" \
  --network "$NETWORK" \
  -e NETBOX_URL="$NETBOX_URL" \
  -e NETBOX_TOKEN="$NETBOX_TOKEN" \
  -e TRANSPORT=http \
  -e HOST=0.0.0.0 \
  -e PORT=8000 \
  -e VERIFY_SSL="${VERIFY_SSL:-true}" \
  -e ENABLE_PLUGIN_DISCOVERY="${ENABLE_PLUGIN_DISCOVERY:-false}" \
  -e LOG_LEVEL="${LOG_LEVEL:-INFO}" \
  "$NETBOX_MCP_IMAGE" >/dev/null

docker rm -f "$OPENWEBUI_CONTAINER" >/dev/null 2>&1 || true
docker run -d \
  --name "$OPENWEBUI_CONTAINER" \
  --network "$NETWORK" \
  -p "$OPENWEBUI_BIND:$OPENWEBUI_PORT:8080" \
  -e OLLAMA_BASE_URL="$OLLAMA_BASE_URL" \
  -e WEBUI_SECRET_KEY="$WEBUI_SECRET_KEY" \
  -v open-webui:/app/backend/data \
  "$OPENWEBUI_IMAGE" >/dev/null

wait_for_openwebui
configure_openwebui_mcp
docker restart "$OPENWEBUI_CONTAINER" >/dev/null
wait_for_openwebui

cat <<EOF
Demo is running.

OpenWebUI:       http://localhost:$OPENWEBUI_PORT
NetBox URL:      $NETBOX_URL
MCP server URL:  $MCP_URL

Next:
  ./test.sh
EOF
