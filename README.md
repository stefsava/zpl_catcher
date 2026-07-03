# ZPL Catcher

ZPL Catcher is a virtual ZPL printer for development, testing, and label preview. It starts one Ruby process with two listeners:

- raw TCP on port `9100`, like a Zebra network printer;
- HTTP web UI on port `19100`, for dashboard, settings, logs, test jobs, preview, deletion, and optional forwarding to a real printer.

The first version intentionally does not implement a local ZPL renderer. If rendering is enabled, ZPL is sent to the Labelary API and the PNG/PDF response is stored locally.

## Install

```sh
bundle install
bundle exec zpl_catcher
```

Default startup:

```text
ZPL Catcher started
ZPL listener: 0.0.0.0:9100
Web UI:       http://127.0.0.1:19100
Data dir:     ~/.zpl_catcher
```

The default data directory is `~/.zpl_catcher`. On first run, ZPL Catcher creates:

```text
~/.zpl_catcher/
  config.yml
  zpl_catcher.sqlite3
  zpl_catcher.log
  jobs/
  tmp/
```

Each job is stored under `jobs/YYYY/MM/DD/<uuid>/` with `job.zpl` and optional rendered `preview.png` and `preview.pdf`.

## Usage

Start with defaults:

```sh
zpl_catcher
```

Start with explicit options:

```sh
zpl_catcher --zpl-host 0.0.0.0 --zpl-port 9100 --http-host 127.0.0.1 --http-port 19100 --data-dir ~/.zpl_catcher
```

Open the dashboard:

```text
http://localhost:19100
```

Health/version endpoints:

```text
http://localhost:19100/healthz
http://localhost:19100/api/version
```

The dashboard uses Server-Sent Events (`/events`) to update the jobs table when jobs are received, rendered, deleted, or forwarded. It does not poll and does not reload the full page.

Send a test label with netcat:

```sh
echo '^XA^FO50,50^ADN,36,20^FDTest Label^FS^XZ' | nc localhost 9100
```

Configure Odoo or another system to print to the host running ZPL Catcher on TCP port `9100`.

Important: port `9100` receives raw print jobs and must only be reachable from localhost, a trusted LAN, or a VPN. Do not expose it to the public Internet.

## Configuration

The generated `config.yml` is commented and can be edited manually. Changes to bind addresses or ports require a process restart.

Precedence order:

1. CLI options
2. environment variables
3. `config.yml`
4. internal defaults

Supported environment variables:

```text
ZPL_CATCHER_DATA_DIR
ZPL_CATCHER_ZPL_HOST
ZPL_CATCHER_ZPL_PORT
ZPL_CATCHER_HTTP_HOST
ZPL_CATCHER_HTTP_PORT
ZPL_CATCHER_RENDERER_ENABLED
ZPL_CATCHER_LABELARY_BASE_URL
```

Useful CLI options:

```text
--zpl-host
--zpl-port
--http-host
--http-port
--data-dir
--config
--no-render
--label-width
--label-height
--dpi
--dpmm
--generate-pdf
--version
--help
```

## Labelary rendering

When `renderer.enabled` is true, ZPL Catcher sends the original ZPL body with `POST` to:

```text
{labelary_base_url}/v1/printers/{dpmm}/labels/{width}x{height}/{index}/
```

Example:

```text
http://api.labelary.com/v1/printers/8dpmm/labels/4x6/0/
```

PNG uses `Accept: image/png`. PDF uses `Accept: application/pdf`.

Privacy note: if Labelary rendering is enabled, label contents are sent to an external service. Disable remote rendering when labels may contain sensitive data or offline operation is required:

```sh
zpl_catcher --no-render
```

You can change label width, height, unit, DPI, DPMM, renderer timeout/retry/cache behavior, retention, UI display options, Basic Auth, and real-printer forwarding in `/settings`. Units are selected from inches, millimeters, or centimeters. Labelary receives dimensions in inches, so metric values are converted before rendering.

Built-in DPI mapping:

- `203 dpi` -> `8dpmm`
- `300 dpi` -> `12dpmm`
- `600 dpi` -> `24dpmm`

## Real printer forwarding

The advanced "send to real printer" feature is disabled by default. When enabled, ZPL Catcher sends the original `job.zpl` bytes to a real Zebra-compatible printer over raw TCP, normally `host:9100`.

Use this only on a trusted LAN or VPN. ZPL Catcher does not use CUPS, OS printer drivers, USB printers, or printer discovery in this version.

Manual forwarding is available from the job detail page. Optional automatic forwarding can be enabled with care through:

```yaml
real_printer:
  enabled: true
  default_host: "printer.lan"
  default_port: 9100
  auto_forward_enabled: true
```

Preview should conceptually come before real printing. Automatic forwarding is an advanced option.

## Docker or Podman

Build and run with Docker Compose or Podman Compose:

```sh
docker compose up --build
```

or:

```sh
podman compose up --build
```

The compose file exposes:

- `9100:9100`
- `19100:19100`

and mounts:

```text
./data:/app/data
```

Inside the container the default data directory is `/app/data`.

## Development

Run tests:

```sh
bundle exec rake test
```

Submit a test job through the web UI at:

```text
http://localhost:19100/test
```
