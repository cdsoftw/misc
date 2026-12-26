# 1st-Gen Chromecast Wi-Fi Setup Workaround (PowerShell 7+)

Idempotent PowerShell script to connect a factory-reset **1st-gen Chromecast (2013)** to a 2.4 GHz Wi-Fi network via its local setup API, without the Google Home app.

## Requirements
- **PowerShell 7+** (`pwsh`) — Windows PowerShell 5.1 does not support `ImportRSAPublicKey`.
- `curl.exe` (included on Windows 10/11).
- PC connected directly to the Chromecast's setup hotspot (e.g., `ChromecastXXXX`, default IP `192.168.255.249`).

## Usage

```powershell
# Unblock if downloaded
Unblock-File -Path .\Connect-ChromecastGen1.ps1

# Run interactively (prompts securely for Wi-Fi password)
.\Connect-ChromecastGen1.ps1 -Ssid "Your24GHzSSID"

# Optional: keep the setup hotspot up until the Chromecast joins the router
.\Connect-ChromecastGen1.ps1 -Ssid "Your24GHzSSID" -KeepHotspotUntilConnected