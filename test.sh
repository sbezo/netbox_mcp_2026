#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

OPENWEBUI_CONTAINER="${OPENWEBUI_CONTAINER:-open-webui}"
NETBOX_MCP_CONTAINER="${NETBOX_MCP_CONTAINER:-netbox-mcp-server}"
MCP_URL="http://$NETBOX_MCP_CONTAINER:8000/mcp"

docker exec -i "$OPENWEBUI_CONTAINER" python - "$MCP_URL" <<'PY'
import asyncio
import json
import sys

from open_webui.utils.mcp.client import MCPClient

mcp_url = sys.argv[1]


async def main():
    client = MCPClient()
    await client.connect(mcp_url)

    specs = await client.list_tool_specs()
    names = [tool["name"] for tool in specs]

    print("MCP tools:")
    for name in names:
        print(f"  - {name}")

    result = await client.call_tool(
        "netbox_get_objects",
        {
            "object_type": "dcim.site",
            "filters": {},
            "fields": ["id", "name", "status"],
            "limit": 2,
        },
    )

    text = result[0]["text"]
    data = json.loads(text)

    print()
    print("NetBox sites test:")
    print(f"  count: {data['count']}")
    for site in data["results"]:
        print(f"  - {site['id']}: {site['name']} ({site['status']['label']})")

    await client.disconnect()


asyncio.run(main())
PY
