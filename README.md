# Getting Started with OpenWebUI and NetBox MCP

This repository runs a minimal demo:

- OpenWebUI in Docker
- the official NetBox Labs MCP server in Docker
- a direct Streamable HTTP MCP connection from OpenWebUI to NetBox MCP

## Requirements

- Docker
- a running NetBox instance
- a NetBox API token

## Configure NetBox

Create `.netbox_env` from the example:

```bash
cp .netbox_env.example .netbox_env
```

Edit it:

```bash
NETBOX_URL=https://your-netbox.example.com/
NETBOX_TOKEN=nbt_your_token
```

`NETBOX_URL` should be the NetBox base URL, not `/api/status/`.

## Start

```bash
./start.sh
```

The script starts:

- `open-webui` at `http://localhost:3000`
- `netbox-mcp-server` on the private Docker network `netbox-mcp`

OpenWebUI is bound to localhost by default.

It also configures OpenWebUI with this MCP server URL:

```text
http://netbox-mcp-server:8000/mcp
```

## Test

First run the command-line test:

```bash
./test.sh
```

Expected result: the script prints the NetBox MCP tool names and a small list of NetBox sites.

Then test in OpenWebUI:

1. Open `http://localhost:3000`.
2. Start a new chat.
3. Enable the `NetBox MCP` tool for the chat.
4. Ask:

```text
Use NetBox MCP to list 5 NetBox sites. Return only id, name, and status.
```

If the model does not call the tool, select a model that supports tool calling.

## Stop

```bash
./stop.sh
```

This stops the containers but keeps the `open-webui` Docker volume, so your OpenWebUI data remains.

## Useful Commands

```bash
docker logs netbox-mcp-server
docker logs open-webui
docker ps --filter name=open-webui --filter name=netbox-mcp-server
```

## Images Used

- `ghcr.io/open-webui/open-webui:main`
- `netboxlabs/netbox-mcp-server:latest`
