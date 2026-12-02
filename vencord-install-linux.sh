#!/bin/bash
set -e

if [ "$(id -u)" -eq 0 ]; then
    echo "Run me as a normal user, not root!"
    exit 1
fi

echo "Setting up Vencord Autopatcher..."

# Create necessary local directories
mkdir -p "$HOME/.local/bin"
mkdir -p "$HOME/.local/share/applications"

# ==========================================
# 1. GENERATE THE BACKGROUND INSTALLER
# ==========================================
cat << 'EOF' > "$HOME/.local/bin/install-vencord.sh"
#!/bin/sh
set -e

outfile=$(mktemp --tmpdir="$HOME" vencord_installer.XXXXXX)
custom_dist=$(mktemp --tmpdir="$HOME" custom_dist.XXXXXX.tar.gz)
trap 'rm -f "$outfile" "$custom_dist"' EXIT

echo "Downloading Official Installer to patch Discord..."
curl -sS https://github.com/Vendicated/VencordInstaller/releases/latest/download/VencordInstallerCli-Linux \
    --output "$outfile" --location --fail
chmod +x "$outfile"

elevated=0
# pkexec is first so it triggers a GUI password prompt if run in the background
for elevate in pkexec run0 sudo doas; do
    if command -v $elevate >/dev/null; then
        echo "Elevating with $elevate to patch Discord..."
        # -install flag ensures it runs without asking for keyboard input
        $elevate env "XDG_CONFIG_HOME=$XDG_CONFIG_HOME" "SUDO_USER=$(whoami)" "$outfile" -install
        elevated=1
        break
    fi
done

if [ "$elevated" -eq 0 ]; then
    echo "Please install pkexec, sudo, run0, or doas to continue."
    exit 1
fi

echo "Downloading custom Vencord build from princessmiku/Vencord..."
curl -sS "https://github.com/princessmiku/Vencord/releases/latest/download/dist.tar.gz" \
    --output "$custom_dist" --location --fail

VENCORD_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/Vencord"
echo "Applying custom build..."
rm -rf "$VENCORD_DIR/dist"
tar -xzf "$custom_dist" -C "$VENCORD_DIR"
EOF

chmod +x "$HOME/.local/bin/install-vencord.sh"

# ==========================================
# 2. GENERATE THE AUTO-CHECK WRAPPER
# ==========================================
cat << 'EOF' > "$HOME/.local/bin/discord-wrapper.sh"
#!/bin/bash

# Look for Discord across all common distro and local paths
for path in \
    $HOME/.config/discord/app-*/resources/app.asar \
    "$HOME/.config/discord/resources/app.asar" \
    $HOME/.var/app/com.discordapp.Discord/config/discord/app-*/resources/app.asar \
    "/opt/Discord/resources/app.asar" \
    "/opt/discord/resources/app.asar" \
    "/usr/share/discord/resources/app.asar" \
    "/usr/lib/discord/resources/app.asar" \
    "/usr/lib64/discord/resources/app.asar" \
    "/usr/lib64/Discord/resources/app.asar"; do
    if [ -f "$path" ]; then
        ASAR_PATH="$path"
        break
    fi
done

if [ -z "$ASAR_PATH" ]; then
    echo "Could not find app.asar! Make sure Discord is installed."
    exec discord "$@" # Fallback launch
fi

# Check if Discord updated and wiped the patch
if [ -f "$ASAR_PATH" ] && ! grep -q "Vencord" "$ASAR_PATH" 2>/dev/null; then
    echo "Vencord patch missing! Repatching..."
    "$HOME/.local/bin/install-vencord.sh"
fi

# Launch Discord and pass any arguments (like invite links)
exec /usr/bin/discord "$@"
EOF

chmod +x "$HOME/.local/bin/discord-wrapper.sh"

# ==========================================
# 3. HIJACK THE DESKTOP SHORTCUT
# ==========================================
DESKTOP_FILE="/usr/share/applications/discord.desktop"

if [ -f "$DESKTOP_FILE" ]; then
    echo "Hooking Discord desktop shortcut..."
    # Replace the executable path but leave arguments (like %U) intact
    sed "s|^Exec=/usr/bin/discord|Exec=$HOME/.local/bin/discord-wrapper.sh|g" "$DESKTOP_FILE" > "$HOME/.local/share/applications/discord.desktop"
    
    # Update the desktop database so the system recognizes the new shortcut immediately
    update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
else
    echo "Warning: Could not find system discord.desktop file. Make sure Discord is installed."
fi

# ==========================================
# 4. RUN INITIAL INSTALLATION
# ==========================================
echo "Setup complete! Running the initial installation..."
"$HOME/.local/bin/install-vencord.sh"

echo ""
echo "======================================================"
echo "SUCCESS! Custom Vencord is installed and auto-patching"
echo "is enabled. You can now launch Discord normally."
echo "======================================================"
