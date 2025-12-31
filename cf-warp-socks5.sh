#!/bin/bash

# =========================================================
# Cloudflare WARP Manager (Install & Uninstall)
# Optimized for Debian VPS (BuyVM etc.)
# Fixes "Registration Missing" by cleaning old data.
# =========================================================

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'                                         YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Helper: Check Root
check_root() {                                                 if [ "$EUID" -ne 0 ]; then
        echo -e "${RED}Error: Please run as root.${NC}"            exit 1
    fi                                                     }

# =========================================================
# INSTALL FUNCTION
# =========================================================
install_warp() {
    echo -e "${GREEN}=== Start Installing Cloudflare WARP (SOCKS5 Mode) ===${NC}"

    # 1. Install Dependencies
    echo -e "${CYAN}[1/7] Installing dependencies & Adding Repo...${NC}"
    apt update -y
    apt install -y curl gpg lsb-release

    # 2. Stop Service & CLEAN DIRTY DATA (The Fix)
    echo -e "${CYAN}[2/7] Cleaning old configurations (Factory Reset)...${NC}"
    # If service exists, stop it
    if systemctl is-active --quiet warp-svc; then
        systemctl stop warp-svc
    fi
    # CRITICAL: Delete old keys/registration to prevent "Registration Missing"
    rm -rf /var/lib/cloudflare-warp/*
    rm -rf /etc/cloudflare-warp/*
    echo "Old configuration wiped."

    # 3. Add Repo & Install
    curl -fsSL https://pkg.cloudflareclient.com/pubkey.gpg | gpg --yes --dearmor --output /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg
    echo "deb [signed-by=/usr/share/keyrings/cloudflare-warp-archive-keyring.gpg] https://pkg.cloudflareclient.com/ $(lsb_release -cs) main" | tee /etc/apt/sources.list.d/cloudflare-client.list

    apt update -y
    apt install -y cloudflare-warp

    # 4. Start Service & Wait
    echo -e "${CYAN}[3/7] Starting WARP Daemon...${NC}"
    systemctl enable warp-svc
    systemctl restart warp-svc

    echo -e "${YELLOW}Waiting 10 seconds for daemon to initialize (Crucial for VPS)...${NC}"
    sleep 10

    # 5. Register
    echo -e "${CYAN}[4/7] Registering Client...${NC}"
    # Try New CLI first, then Old CLI
    if echo "y" | warp-cli registration new >/dev/null 2>&1; then
        echo -e "${GREEN}Registration (New CLI) sent.${NC}"
    elif echo "y" | warp-cli register >/dev/null 2>&1; then
        echo -e "${GREEN}Registration (Old CLI) sent.${NC}"
    else
        echo -e "${YELLOW}Warning: Registration command might have failed or device is already registered.${NC}"
    fi

    echo "Waiting 5 seconds for registration to sync..."
    sleep 5

    # 6. Configure SOCKS5
    PROXY_PORT=40000
    echo -e "${CYAN}[5/7] Setting SOCKS5 Mode (Port: $PROXY_PORT)...${NC}"

    # Disconnect first
    warp-cli disconnect >/dev/null 2>&1

    # Set Mode
    if warp-cli mode proxy >/dev/null 2>&1; then
        # New CLI
        warp-cli proxy port $PROXY_PORT >/dev/null 2>&1
    else
        # Old CLI
        warp-cli set-mode proxy >/dev/null 2>&1
        warp-cli set-proxy-port $PROXY_PORT >/dev/null 2>&1
    fi

    # 7. Connect
    echo -e "${CYAN}[6/7] Connecting...${NC}"
    warp-cli connect

    echo "Waiting 5 seconds for connection..."
    sleep 5

    # 8. Verify
    echo -e "${CYAN}[7/7] Verification...${NC}"

    STATUS=$(warp-cli status 2>&1)
    echo -e "--- Client Status ---\n$STATUS\n---------------------"

    TEST_RESULT=$(curl -s -x socks5h://127.0.0.1:$PROXY_PORT https://www.cloudflare.com/cdn-cgi/trace)

    if [[ $TEST_RESULT == *"warp=on"* ]]; then
        echo -e "${GREEN}============================================${NC}"
        echo -e "${GREEN} SUCCESS! WARP SOCKS5 is Ready.${NC}"
        echo -e "${GREEN}============================================${NC}"
        echo -e "Proxy: 127.0.0.1:$PROXY_PORT"
    else
        echo -e "${RED}WARNING: Connection test failed. Check 'warp-cli status'.${NC}"
        echo "$TEST_RESULT"
    fi
}

# =========================================================
# UNINSTALL FUNCTION
# =========================================================
uninstall_warp() {
    AUTO_YES=$1

    echo -e "${RED}=== WARP Uninstallation Mode ===${NC}"

    if [[ "$AUTO_YES" != "-y" ]]; then
        read -p "This will remove WARP and all configs. Continue? [y/N]: " confirm
        if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
            echo "Aborted."
            exit 0
        fi
    fi

    echo -e "${YELLOW}Stopping service...${NC}"
    systemctl stop warp-svc >/dev/null 2>&1
    systemctl disable warp-svc >/dev/null 2>&1

    echo -e "${YELLOW}Removing package...${NC}"
    apt purge -y cloudflare-warp >/dev/null 2>&1
    apt autoremove -y >/dev/null 2>&1

    echo -e "${YELLOW}Cleaning files and repos...${NC}"
    # Remove configs
    rm -rf /var/lib/cloudflare-warp
    rm -rf /etc/cloudflare-warp
    rm -rf /root/.cloudflare-warp

    # Remove Repo & Keys
    rm -f /etc/apt/sources.list.d/cloudflare-client.list
    rm -f /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg

    echo -e "${YELLOW}Updating apt cache...${NC}"
    apt update >/dev/null 2>&1

    echo -e "${GREEN}Done. Cloudflare WARP has been completely removed.${NC}"
}

# =========================================================
# MAIN LOGIC
# =========================================================
check_root

MODE=$1
FLAG=$2

case "$MODE" in
    uninstall)
        uninstall_warp "$FLAG"
        ;;
    *)
        install_warp
        ;;
esac
