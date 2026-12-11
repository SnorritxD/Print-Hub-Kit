# Print-Hub-Kit

Automated Docker installer and service stack for **Spoolman**, **Diun** (with Discord notifications), **OctoEverywhere**, and **Mobileraker Companion** on a **Raspberry Pi (64-bit)** or **mini PC**.

## 📖 Overview

This project sets up a dedicated central hub on a Raspberry Pi (64-bit) or mini PC to run 3D printing support services in Docker instead of burdening your 3D printer mainboard or host:

* **Docker & Docker Compose v2**: Automatically checked and installed if not already present.
* **Spoolman**: Centralized filament spool tracking (`port 7912`) with `SPOOLMAN_CORS_ORIGIN` support for Fluidd, Mainsail, and OrcaSlicer.
* **Diun**: Watches Docker container images for updates and sends Discord webhook notifications.
* **OctoEverywhere**: Remote access, monitoring, and notifications for your 3D printing setup.
* **Mobileraker Companion**: Companion notifications and Klipper/Moonraker integration.

## ✨ Features

| Feature | Description |
| :--- | :--- |
| 🐳 **Automated Docker Setup** | Installs Docker and Docker Compose v2 automatically if missing. |
| 🧵 **Spoolman + CORS Ready** | Prompts for your timezone and printer IP(s) so browser clients can connect cleanly. |
| 🔔 **Diun Discord Alerts** | Sends update alerts via your own Discord webhook URL. |
| 📡 **OctoEverywhere Support** | Interactive setup for your OctoEverywhere credentials and printer/host URL. |
| 📱 **Mobileraker Companion** | Interactive setup for Moonraker URL, API key, and Telegram/Discord notifications. |
| 🔒 **Secrets Kept Local** | Writes your values to `.env` (gitignored) and stages runtime files in `~/print-hub-kit-runtime`. |

> **Important:** Always enter **your own printer IP(s)** for `SPOOLMAN_CORS_ORIGIN` during installation (for Fluidd / Mainsail / OrcaSlicer) and **your own Raspberry Pi or mini PC IP address** (`<YOUR_HUB_IP>`) in `moonraker.conf` on your printer — never copy someone else's IP address, and do not commit real tokens, webhooks, or API keys to Git.

## 🚀 How to Install on a Raspberry Pi or Mini PC

Your host should have:

* Raspberry Pi OS (64-bit) or a Linux mini PC.
* SSH or terminal access.
* Internet access.
* `git` installed.

### 1. Install `git` (if not already installed)

    sudo apt-get update && sudo apt-get install -y git

### 2. Clone the repository

    git clone https://github.com/SnorritxD/Print-Hub-Kit.git
    cd Print-Hub-Kit

### 3. Run the interactive installer

    chmod +x scripts/install.sh
    ./scripts/install.sh

Follow the prompts step by step:

1. **Docker**: Verified or installed automatically. (If `docker` requires `sudo` right after a fresh install, re-login to refresh group permissions.)
2. **Spoolman**: Enter your timezone (for example `Europe/Amsterdam`), port (default `7912`), and **your own printer IP(:port)** (comma-separated for multiple printers).
3. **Diun**: Enter **your own Discord webhook URL** for container update notifications.
4. **OctoEverywhere**: Enter **your own OctoEverywhere token/key** and **printer/host URL**, then choose whether to start the container.
5. **Mobileraker Companion**: Enter **your own Moonraker URL** (and optional API key, Telegram bot token/chat IDs, or Discord webhook URL), then choose whether to start the container.

To update configuration values later, run `./scripts/install.sh` again inside `Print-Hub-Kit`.

## ⚙️ 3D Printer Configuration (`moonraker.conf`)

On **your own 3D printer**, open `moonraker.conf` and add or update the `[spoolman]` section. Replace `<YOUR_HUB_IP>` with **your own Raspberry Pi or mini PC IP address** (do not use another host's IP):

    [spoolman]
    server: http://<YOUR_HUB_IP>:7912
    #   URL to the Spoolman instance. This parameter must be provided.
    sync_rate: 5
    #   The interval, in seconds, between sync requests with the
    #   Spoolman server.  The default is 5.

Restart Moonraker on your printer after saving `moonraker.conf`.

## ➕ Adding Additional Printers Later

You can add another 3D printer later without interrupting existing stacks:

1. Create per-printer service directories and `docker-compose.yml` files (for example under `~/3d-services/<printer-name>/mobileraker` and `~/3d-services/<printer-name>/octoeverywhere`, or re-run `./scripts/install.sh` and stage per printer).
2. Set a unique top-level project name (`name:`) in each `docker-compose.yml` (for example `name: mobileraker-<printer-name>` and `name: octoeverywhere-<printer-name>`) so Compose stacks stay isolated and do not trigger container name conflicts or orphan container warnings during updates.
3. Add the new printer's IP/origin to `SPOOLMAN_CORS_ORIGIN` if needed, configure `[spoolman]` in `moonraker.conf` on the new printer, and start its stack:

       cd ~/3d-services/<printer-name>/<service> && docker compose pull && docker compose up -d

## 🙏 Upstream Projects & Credits

This repository orchestrates existing open-source and third-party projects; full credit belongs to their respective authors and maintainers:

* **Spoolman**: https://github.com/Donkie/Spoolman
* **Diun**: https://github.com/crazy-max/diun
* **OctoEverywhere**: https://github.com/QuinnDamerell/OctoPrint-OctoEverywhere
* **Mobileraker Companion**: https://github.com/Clon1998/mobileraker_companion

## 📄 License

The original parts of **Print-Hub-Kit** (such as scripts, templates, and documentation in this repository) are provided as-is under the [MIT License](LICENSE). This license applies strictly to the original contents of this repository and **not** to the separate upstream projects or third-party Docker images it references and orchestrates, which remain governed by their own respective licenses and terms. Always verify your network settings, credentials, and backups before deploying changes.
