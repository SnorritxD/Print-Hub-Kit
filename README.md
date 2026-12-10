# Print Hub Kit

Installs **Docker** and then interactively configures and deploys **Spoolman**, **Diun** (with Discord notifications), **OctoEverywhere**, and **Mobileraker Companion** on a Raspberry Pi (64-bit) or mini PC.

## Installation on Raspberry Pi or Mini PC

1. Clone the repository and run the installer script:

    git clone <YOUR_GITHUB_REPO_URL> print-hub-kit
    cd print-hub-kit
    chmod +x scripts/install.sh
    ./scripts/install.sh

2. Follow the interactive prompts in order:
   - **Docker**: Installed automatically if not already present.
   - **Spoolman**: Enter your own timezone (e.g., `Europe/Amsterdam`) and the IP address (and port if applicable) of your printer or printers for `SPOOLMAN_CORS_ORIGIN`.
   - **Diun**: Enter your own Discord webhook URL for container update notifications.
   - **OctoEverywhere**: Enter your own OctoEverywhere configuration values.
   - **Mobileraker**: Enter your own Mobileraker Companion configuration values.

## 3D Printer Configuration (`moonraker.conf`)

On **your own 3D printer**, add the `[spoolman]` section to `moonraker.conf` and replace `<YOUR_HUB_IP>` with **your own Raspberry Pi or mini PC IP address** (where Spoolman runs on port `7912`):

    [spoolman]
    server: http://<YOUR_HUB_IP>:7912
    sync_rate: 5

> **Important:** Use **your own printer IP(s)** for `SPOOLMAN_CORS_ORIGIN` during installation (for Fluidd / Mainsail / OrcaSlicer) and **your own hub IP** (`<YOUR_HUB_IP>:7912`) in `moonraker.conf` on the printer.
