# Print Hub Kit

Installs **Docker** and interactively configures and deploys **Spoolman**, **Diun** (with Discord notifications), **OctoEverywhere**, and **Mobileraker Companion** on a **Raspberry Pi (64-bit)** or **mini PC**, offloading background services from your 3D printer.

## How to Install on a Raspberry Pi or Mini PC

1. Open a terminal on your Raspberry Pi or mini PC (connected via SSH or locally) and make sure `git` is installed:

    sudo apt-get update && sudo apt-get install -y git

2. Clone this repository and enter the project folder:

    git clone https://github.com/SnorritxD/Print-Hub-Kit.git
    cd Print-Hub-Kit

3. Make the installer script executable and run it:

    chmod +x scripts/install.sh
    ./scripts/install.sh

4. Follow the interactive prompts in order:
   - **Step 1 — Docker**: Automatically checks for Docker and Docker Compose v2 and installs them if missing. (On a fresh Raspberry Pi or Linux host, re-login if `docker` commands require `sudo` afterward.)
   - **Step 2 — Spoolman**: Enter your local **timezone** (for example `Europe/Amsterdam`), the host port (default `7912`), and **your own printer IP address(es)** (with port if needed, comma-separated for multiple printers) so `SPOOLMAN_CORS_ORIGIN` allows browser access from Fluidd, Mainsail, or OrcaSlicer.
   - **Step 3 — Diun**: Enter **your own Discord webhook URL** to receive notifications when watched container images have updates.
   - **Step 4 — OctoEverywhere**: Enter **your own OctoEverywhere values** (token/key and printer/host URL) and choose whether to start the container.
   - **Step 5 — Mobileraker Companion**: Enter **your own Mobileraker values** (Moonraker URL, optional API key, and optional Telegram or Discord notification settings) and choose whether to start the container.

5. Your local `.env` file (ignored by Git) stores your settings, and runtime compose files are placed in `~/print-hub-kit-runtime`. To update or re-run configuration later, run `./scripts/install.sh` again inside `Print-Hub-Kit`.

## 3D Printer Configuration (`moonraker.conf`)

On **your own 3D printer**, open `moonraker.conf` and add or update the `[spoolman]` section. Replace `<YOUR_HUB_IP>` with **your own Raspberry Pi or mini PC IP address** (where Spoolman runs on port `7912`):

    [spoolman]
    server: http://<YOUR_HUB_IP>:7912
    sync_rate: 5

Restart Moonraker on your printer after saving `moonraker.conf`.

> **Important:** Always enter **your own printer IP(s)** for `SPOOLMAN_CORS_ORIGIN` during installation (for Fluidd / Mainsail / OrcaSlicer) and **your own hub IP** (`<YOUR_HUB_IP>:7912`) in `moonraker.conf` on the printer.

## Upstream Projects & Credits

This repository orchestrates existing open-source and third-party projects; all credit for those applications belongs to their respective authors and maintainers:

- **Spoolman**: https://github.com/Donkie/Spoolman
- **Diun**: https://github.com/crazy-max/diun
- **OctoEverywhere**: https://github.com/octoeverywhere
- **Mobileraker Companion**: https://github.com/Clon1998/mobileraker_companion

## License

This project is licensed under the [MIT License](LICENSE).
