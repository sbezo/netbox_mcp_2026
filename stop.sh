#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

OPENWEBUI_CONTAINER="${OPENWEBUI_CONTAINER:-open-webui}"
NETBOX_MCP_CONTAINER="${NETBOX_MCP_CONTAINER:-netbox-mcp-server}"

docker rm -f "$OPENWEBUI_CONTAINER" "$NETBOX_MCP_CONTAINER" >/dev/null 2>&1 || true

echo "Stopped demo containers. The open-webui Docker volume was kept."
