🌡️ Linux Temperature Monitor Daemon
temp-monitor is a lightweight, robust Bash script designed to protect Linux servers and workstations from overheating. It monitors hardware temperatures in real-time, providing webhook alerts for warning thresholds and triggering emergency actions (Shutdown or Restart) for critical thresholds.

✨ Features
Interactive Configuration: A simple wizard scans your system, detects sensors, and sets thresholds per device.

Configurable Actions: Choose between Shutdown or Restart for critical thermal events (per sensor).

Smart Defaults: Auto-detects hardware-reported critical limits to suggest safe thresholds.

Multi-Distro Support: Auto-installs dependencies (lm-sensors, curl) via apt, yum, dnf, apk, or pacman.

Webhook Alerts: Sends JSON payloads to any URL (Slack, Discord, custom) on warning thresholds.

Verbose Mode: Real-time console output for testing and calibration.

📦 Dependencies
The script automatically checks for and attempts to install:

lm-sensors

curl

awk

🚀 Installation
Download and Save: Save the script code into a file named temp-monitor.

Make executable:

Bash

chmod +x temp-monitor
⚙️ Configuration
Run the wizard to set up sensors and actions.

Bash

./temp-monitor --configure
Configuration Steps:

Dependency Check: Verifies OS and installs tools.

Webhook Setup: Input your webhook URL (optional).

Sensor Setup: For each sensor found:

Monitor: (y/n)

Alert Temp: Temp to trigger webhook.

Critical Temp: Temp to trigger action.

Critical Action: Choose (1) Shutdown or (2) Restart.

🖥️ Usage
1. Run in Foreground (Testing)
Start the monitor to verify it works. sudo is required for shutdown/reboot commands.

Bash

sudo ./temp-monitor --start
2. Run with Verbose Output
See exactly what the script is reading and which action is configured.

Bash

sudo ./temp-monitor --start --verbose
Output Example:

Plaintext

--- Check at 10:15:30 ---
  Sensor: Core 0 | Temp: 45.0°C | Config [A:80, C:95, Act:shutdown] -> OK
  Sensor: GPU    | Temp: 70.0°C | Config [A:85, C:90, Act:restart]  -> OK
3. Run as a Background Daemon
To keep the script running permanently:

Bash

nohup sudo ./temp-monitor --start > /dev/null 2>&1 &
📂 File Structure
Files are stored in ~/.temp-monitor/:

sensors.conf: Stores config: Name|Alert|Crit|Action.

settings.conf: Stores Webhook URL and Check Interval.

monitor.log: Timestamps of Alerts and Critical events.

⚠️ Disclaimer
Use at your own risk. This script executes system commands (shutdown -h or shutdown -r) when critical thresholds are met. Ensure your thresholds are set correctly to avoid accidental data loss. Always test with --verbose.
