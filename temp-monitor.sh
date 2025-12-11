#!/bin/bash

# ==========================================
# CONSTANTS & PATHS
# ==========================================
APP_DIR="$HOME/.temp-monitor"
CONFIG_FILE="$APP_DIR/sensors.conf"
SETTINGS_FILE="$APP_DIR/settings.conf"
LOG_FILE="$APP_DIR/monitor.log"
VERBOSE=false

# Colors for UI
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
GREY='\033[0;90m'
NC='\033[0m' # No Color

# ==========================================
# HELPER FUNCTIONS
# ==========================================

log_message() {
    echo -e "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

get_install_cmd() {
    SENSOR_PKG="lm-sensors"
    if command -v apt-get &> /dev/null; then
        INSTALL_CMD="sudo apt-get update && sudo apt-get install -y"
    elif command -v apt &> /dev/null; then
        INSTALL_CMD="sudo apt update && sudo apt install -y"
    elif command -v apk &> /dev/null; then
        INSTALL_CMD="sudo apk update && sudo apk add"
    elif command -v dnf &> /dev/null; then
        INSTALL_CMD="sudo dnf install -y"
        SENSOR_PKG="lm_sensors"
    elif command -v yum &> /dev/null; then
        INSTALL_CMD="sudo yum install -y"
        SENSOR_PKG="lm_sensors"
    elif command -v pacman &> /dev/null; then
        INSTALL_CMD="sudo pacman -Sy --noconfirm"
        SENSOR_PKG="lm_sensors"
    else
        INSTALL_CMD="MANUAL"
    fi
}

check_dependencies() {
    get_install_cmd
    
    # 1. Check lm-sensors
    if ! command -v sensors &> /dev/null; then
        echo -e "${YELLOW}Warning: 'lm-sensors' is not installed.${NC}"
        if [ "$INSTALL_CMD" == "MANUAL" ]; then
            echo -e "${RED}Error: Manual installation required for 'lm-sensors'.${NC}"
            exit 1
        fi
        
        read -p "Install it using '$INSTALL_CMD $SENSOR_PKG'? (y/n): " install_choice
        if [[ "$install_choice" =~ ^[Yy]$ ]]; then
            eval "$INSTALL_CMD $SENSOR_PKG"
            if ! command -v sensors &> /dev/null; then exit 1; fi
        else
            exit 1
        fi
    fi

    # 2. Check Hardware Detection
    if ! sensors | grep -q "Adapter"; then
        echo -e "${YELLOW}Sensors installed but no hardware detected.${NC}"
        read -p "Run 'sensors-detect' now? (y/n): " detect_choice
        if [[ "$detect_choice" =~ ^[Yy]$ ]]; then
            sudo sensors-detect
        else
            exit 1
        fi
    fi

    # 3. Check curl
    if ! command -v curl &> /dev/null; then
        echo -e "${YELLOW}Warning: 'curl' is missing.${NC}"
        if [ "$INSTALL_CMD" != "MANUAL" ]; then
             read -p "Install curl now? (y/n): " curl_choice
             if [[ "$curl_choice" =~ ^[Yy]$ ]]; then
                eval "$INSTALL_CMD curl"
             fi
        fi
    fi
}

init_dir() {
    if [ ! -d "$APP_DIR" ]; then
        mkdir -p "$APP_DIR"
    fi
}

# ==========================================
# ACTION SCRIPTS
# ==========================================

action_alert() {
    local sensor_name=$1
    local current_temp=$2
    local threshold=$3
    
    source "$SETTINGS_FILE"
    
    echo -e "${YELLOW}[ALERT] $sensor_name is $current_temp°C (Threshold: $threshold°C)${NC}"
    log_message "ALERT: $sensor_name reached $current_temp°C. Triggering Webhook."

    if [ -n "$WEBHOOK_URL" ]; then
        if command -v curl &> /dev/null; then
            curl -s -o /dev/null -X POST -H "Content-Type: application/json" \
                 -d "{\"text\": \"🔥 High Temperature Alert! $sensor_name is running at $current_temp°C\"}" \
                 "$WEBHOOK_URL"
        else
            log_message "Error: curl not found, cannot send webhook."
        fi
    fi
}

action_critical() {
    local sensor_name=$1
    local current_temp=$2
    local threshold=$3
    local action_type=$4

    # Default to shutdown if undefined
    action_type=${action_type:-shutdown}

    echo -e "${RED}[CRITICAL] $sensor_name is $current_temp°C (Threshold: $threshold°C). ACTION: ${action_type^^}.${NC}"
    log_message "CRITICAL: $sensor_name reached $current_temp°C. Executing: $action_type"
    
    # Sync filesystem to prevent data loss
    sync

    if [ "$action_type" == "restart" ]; then
        /sbin/shutdown -r now "Critical Temp on $sensor_name. Rebooting."
    else
        /sbin/shutdown -h now "Critical Temp on $sensor_name. Shutting down."
    fi
}

# ==========================================
# CONFIGURATION MODE
# ==========================================

run_configure() {
    check_dependencies
    init_dir
    echo -e "${CYAN}=== Temperature Monitor Configuration ===${NC}"

    read -p "Enter Webhook URL for Alerts (Press Enter to skip): " input_url
    read -p "Enter Check Interval in seconds (default 10): " input_interval
    input_interval=${input_interval:-10}

    echo "WEBHOOK_URL=\"$input_url\"" > "$SETTINGS_FILE"
    echo "CHECK_INTERVAL=$input_interval" >> "$SETTINGS_FILE"

    echo -e "\n${YELLOW}Scanning sensors...${NC}"
    mapfile -t sensor_lines < <(sensors | grep "°C")
    > "$CONFIG_FILE"

    if [ ${#sensor_lines[@]} -eq 0 ]; then
        echo -e "${RED}No temperature sensors found!${NC}"
        exit 1
    fi

    for line in "${sensor_lines[@]}"; do
        # Extract Sensor Name
        sensor_label=$(echo "$line" | awk -F ':' '{print $1}' | xargs)
        
        # Extract Current Temp
        current_val=$(echo "$line" | grep -o -E '[+][0-9]+\.[0-9]+' | head -1 | sed 's/+//')

        # Extract Hardware Critical Value (if exists)
        hw_crit=$(echo "$line" | grep -o -E 'crit = \+[0-9]+\.[0-9]+' | grep -o -E '[0-9]+\.[0-9]+' | head -1)

        echo -e "\n----------------------------------------"
        echo -e "Found Sensor: ${CYAN}$sensor_label${NC} (Current: $current_val°C)"
        
        if [ -n "$hw_crit" ]; then
            echo -e "${GREY}  (Sensor reports hardware critical limit at: ${hw_crit}°C)${NC}"
        fi
        
        read -p "Monitor this sensor? (y/n): " monitor_choice
        
        if [[ "$monitor_choice" =~ ^[Yy]$ ]]; then
            read -p "  > Alert Temperature (°C): " alert_val
            
            # Use hardware crit as default if available, else 95
            default_crit=${hw_crit:-95}
            read -p "  > Critical Temperature (°C) [Default: $default_crit]: " crit_val
            crit_val=${crit_val:-$default_crit}

            # Select Action
            echo "  > Action on Critical Event:"
            echo "    1) Shutdown (Power Off)"
            echo "    2) Restart (Reboot)"
            read -p "    Select (1/2) [Default: 1]: " act_selection
            
            if [[ "$act_selection" == "2" ]]; then
                final_act="restart"
            else
                final_act="shutdown"
            fi

            # Format: Name|Alert|Crit|Action
            echo "$sensor_label|$alert_val|$crit_val|$final_act" >> "$CONFIG_FILE"
            echo -e "${GREEN}  Saved: $sensor_label -> Alert:$alert_val | Crit:$crit_val | Action:$final_act${NC}"
        fi
    done

    echo -e "\n${GREEN}Configuration saved.${NC}"
    echo "Run './temp-monitor --start' to begin monitoring."
}

# ==========================================
# MONITOR DAEMON MODE
# ==========================================

run_monitor() {
    if [ ! -f "$CONFIG_FILE" ] || [ ! -f "$SETTINGS_FILE" ]; then
        echo -e "${RED}Configuration not found. Run './temp-monitor --configure' first.${NC}"
        exit 1
    fi

    source "$SETTINGS_FILE"
    CHECK_INTERVAL=${CHECK_INTERVAL:-10}

    # Daemon Hint
    if [ -t 1 ]; then
        echo -e "${CYAN}Info: Running in foreground.${NC}"
        echo -e "${YELLOW}To run as background daemon:${NC} nohup sudo $0 --start > /dev/null 2>&1 &"
        echo -e "---------------------------------------------------------"
        if [ "$VERBOSE" = true ]; then
            echo -e "${GREEN}VERBOSE MODE ON: Echoing every check.${NC}"
        fi
    fi

    log_message "Daemon Started. Interval: ${CHECK_INTERVAL}s"

    while true; do
        current_sensors_output=$(sensors)
        if [ "$VERBOSE" = true ]; then echo -e "${GREY}--- Check at $(date +%H:%M:%S) ---${NC}"; fi

        # Read 4 variables: Name, Alert, Crit, Action
        while IFS='|' read -r sensor_name alert_temp crit_temp action_type; do
            # Default action to shutdown if missing (backward compatibility)
            action_type=${action_type:-shutdown}

            sensor_line=$(echo "$current_sensors_output" | grep "^$sensor_name")
            
            if [ -n "$sensor_line" ]; then
                current_temp=$(echo "$sensor_line" | grep -o -E '[+][0-9]+\.[0-9]+' | head -1 | sed 's/+//')
                if [ -z "$current_temp" ]; then continue; fi

                is_crit=$(awk -v t="$current_temp" -v c="$crit_temp" 'BEGIN {print (t >= c) ? 1 : 0}')
                is_alert=$(awk -v t="$current_temp" -v a="$alert_temp" 'BEGIN {print (t >= a) ? 1 : 0}')

                if [ "$VERBOSE" = true ]; then
                    status="${GREEN}OK${NC}"
                    if [ "$is_alert" -eq 1 ]; then status="${YELLOW}ALERT${NC}"; fi
                    if [ "$is_crit" -eq 1 ]; then status="${RED}CRITICAL ($action_type)${NC}"; fi
                    
                    echo -e "  Sensor: ${CYAN}$sensor_name${NC} | Temp: ${current_temp}°C | Config [A:$alert_temp, C:$crit_temp, Act:$action_type] -> $status"
                fi

                if [ "$is_crit" -eq 1 ]; then
                    action_critical "$sensor_name" "$current_temp" "$crit_temp" "$action_type"
                elif [ "$is_alert" -eq 1 ]; then
                    action_alert "$sensor_name" "$current_temp" "$alert_temp"
                fi
            fi
        done < "$CONFIG_FILE"

        sleep "$CHECK_INTERVAL"
    done
}

# ==========================================
# MAIN ENTRY POINT
# ==========================================

case "$1" in
    --configure)
        run_configure
        ;;
    --start)
        if [[ "$2" == "--verbose" ]]; then
            VERBOSE=true
        fi
        run_monitor
        ;;
    *)
        echo "Usage: $0 {--configure|--start [--verbose]}"
        exit 1
        ;;
esac
