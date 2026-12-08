#!/usr/bin/env -S bash -i

set -eu
set -o pipefail

WSL_DISTRO_NAME=${WSL_DISTRO_NAME:-""}
DPKG_ARCH=$(dpkg --print-architecture 2>/dev/null || echo "")
RAW_ARCH=$(arch)
SHORT_ARCH="$DPKG_ARCH"
if [ "$SHORT_ARCH" = "amd64" ]; then
  SHORT_ARCH="x64"
fi
VERSION_CODENAME=$(source /etc/os-release && echo "$VERSION_CODENAME")
readonly HASHICORP_CODENAME="resolute"
readonly TAILSCALE_CODENAME="resolute"

case "$RAW_ARCH" in
  aarch64)
    ARCH="arm64"
    ;;
  *)
    ARCH="$RAW_ARCH"
    ;;
esac

function get_github_release_version {
  local repo=$(echo "$1" | sed 's|.*github.com/||' | sed 's|/releases.*||')
  local version=$(curl --fail --silent --location "https://api.github.com/repos/$repo/releases/latest" | grep '"tag_name":' | head -n 1 | sed -E 's/.*"v?([^"]+)".*/\1/')
  echo "$version"
}

# flatpak install exits non-zero ("error: App ..., branch ... is already
# installed") when installing a flatpakref URL for an already-installed app,
# so skip the install ourselves to keep this script re-runnable under set -e.
function install_flatpak {
  local app_id="$1"
  shift
  if flatpak list --app --columns=application | grep -qx "$app_id"; then
    echo "Skipping: $app_id is already installed"
  else
    sudo flatpak install --system -y "$@"
  fi
}

#------------------------------ install core utils

sudo apt update
sudo apt -y install curl

# install shell packages
sudo apt -y install \
  fish \
  zsh zsh-doc

#------------------------------ install package sources

# init github cli
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo gpg --dearmor --yes -o /usr/share/keyrings/githubcli-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null

# init tailscale
curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/$TAILSCALE_CODENAME.noarmor.gpg" | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/$TAILSCALE_CODENAME.tailscale-keyring.list" | sudo tee /etc/apt/sources.list.d/tailscale.list

# docker
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu " \
  "$VERSION_CODENAME stable" |
  sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

# mozilla
curl -fsSL https://packages.mozilla.org/apt/repo-signing-key.gpg | sudo gpg --dearmor --yes -o /etc/apt/keyrings/packages.mozilla.gpg

cat <<EOF | sudo tee /etc/apt/sources.list.d/mozilla.sources >/dev/null
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: /etc/apt/keyrings/packages.mozilla.gpg
EOF

echo '
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000
' | sudo tee /etc/apt/preferences.d/mozilla

# lens
if [ "$DPKG_ARCH" = "amd64" ]; then
  curl -fsSL https://downloads.k8slens.dev/keys/gpg | sudo gpg --dearmor --yes -o /usr/share/keyrings/lens-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/lens-archive-keyring.gpg] https://downloads.k8slens.dev/apt/debian stable main" |
    sudo tee /etc/apt/sources.list.d/lens.list >/dev/null
fi

# onedrive
wget -qO - https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/Release.key | gpg --dearmor | sudo tee /usr/share/keyrings/onedrive.gpg >/dev/null
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/onedrive.gpg] https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/ ./" | sudo tee /etc/apt/sources.list.d/onedrive.list

# signal
if [ "$DPKG_ARCH" = "amd64" ]; then
  wget -O- https://updates.signal.org/desktop/apt/keys.asc | gpg --dearmor | sudo tee /usr/share/keyrings/signal-desktop-keyring.gpg >/dev/null
  wget -O- https://updates.signal.org/static/desktop/apt/signal-desktop.sources | sudo tee /etc/apt/sources.list.d/signal-desktop.sources
fi

# terraform
wget -O- https://apt.releases.hashicorp.com/gpg | gpg --dearmor | sudo tee /usr/share/keyrings/hashicorp-archive-keyring.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $HASHICORP_CODENAME main" | sudo tee /etc/apt/sources.list.d/hashicorp.list

# wezterm - https://wezfurlong.org/wezterm
curl -fsSL https://apt.fury.io/wez/gpg.key | sudo gpg --yes --dearmor -o /usr/share/keyrings/wezterm-fury.gpg
echo "deb [signed-by=/usr/share/keyrings/wezterm-fury.gpg] https://apt.fury.io/wez/ * *" | sudo tee /etc/apt/sources.list.d/wezterm.list

# sourcegit
curl -fsSL https://codeberg.org/api/packages/yataro/debian/repository.key | sudo gpg --yes --dearmor -o /usr/share/keyrings/sourcegit.gpg
echo "deb [signed-by=/usr/share/keyrings/sourcegit.gpg, arch=amd64,arm64] https://codeberg.org/api/packages/yataro/debian generic main" | sudo tee /etc/apt/sources.list.d/sourcegit.list

# vscode
wget -qO- https://packages.microsoft.com/keys/microsoft.asc | sudo gpg --yes --dearmor -o /usr/share/keyrings/microsoft.gpg
cat <<EOF | sudo tee /etc/apt/sources.list.d/vscode.sources >/dev/null
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: amd64,arm64,armhf
Signed-By: /usr/share/keyrings/microsoft.gpg
EOF

#------------------------------ install core packages

sudo apt update

sudo apt -y install \
  flatpak \
  snapd

#------------------------------ install utility packages

sudo apt -y install \
  adb \
  bat \
  clonezilla \
  cpu-x \
  wget \
  direnv \
  dos2unix \
  fd-find \
  git git-filter-repo git-lfs \
  glances \
  gparted \
  gnome-browser-connector gnome-tweaks \
  ghostty \
  gnupg gpg ca-certificates \
  jq \
  keychain \
  libarchive-tools \
  libreoffice \
  libsox-fmt-pulse \
  lsd \
  minicom \
  ncdu \
  nethogs \
  nmap \
  onedrive \
  parallel \
  putty \
  ranger \
  rclone \
  remmina \
  ripgrep \
  rpi-imager \
  smartmontools \
  sox \
  stress-ng \
  terraform \
  testdisk \
  traceroute \
  tree \
  unrar \
  wezterm \
  wine \
  wireshark \
  wmctrl \
  wl-clipboard \
  xclip \
  vim-nox \
  zstd

#------------------------------ install packages

sudo snap install dbeaver-ce --classic
sudo snap install firefox
sudo snap install helm --classic
sudo snap install postman
if [ "$DPKG_ARCH" = "amd64" ]; then
  sudo snap install slack
fi
sudo snap install telegram-desktop
sudo snap refresh

#------------------------------ flatpak repos

sudo flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo
install_flatpak io.github.shiftey.Desktop flathub io.github.shiftey.Desktop
install_flatpak io.kinvolk.Headlamp flathub io.kinvolk.Headlamp
install_flatpak io.podman_desktop.PodmanDesktop flathub io.podman_desktop.PodmanDesktop
install_flatpak org.ladybird.Ladybird https://flatpak.ladybird.org/ladybird.flatpakref

if [ "$DPKG_ARCH" = "amd64" ]; then
  install_flatpak com.obsproject.Studio flathub com.obsproject.Studio
  install_flatpak com.usebottles.bottles flathub com.usebottles.bottles
fi
install_flatpak org.gimp.GIMP flathub org.gimp.GIMP
sudo flatpak update --system -y

#------------------------------ general init

mkdir -p "$HOME"/.local/bin

#------------------------------ install packages

# install development packages
sudo apt -y install \
  build-essential cmake \
  zlib1g-dev \
  libbz2-dev liblzma-dev \
  libncurses-dev \
  libreadline-dev libsqlite3-dev libssl-dev llvm \
  libudev-dev \
  libxcb-render0-dev libxcb-shape0-dev libxcb-xfixes0-dev \
  libxml2-dev \
  libyaml-dev \
  swig \
  tk-dev

# install docker and set up group
sudo apt -y install \
  docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo groupadd --force docker
sudo usermod -aG docker "$USER"

# only available on pop os out of the box
sudo apt -y install alacritty || true

# install developer packages
sudo apt -y install \
  code \
  fonts-firacode fonts-hack fonts-jetbrains-mono \
  gh \
  sourcegit \
  tig

if [ "$DPKG_ARCH" = "amd64" ]; then
  sudo apt -y install lens
fi

# claude desktop cowork runs its sandbox in a vm, which needs /dev/kvm access
sudo groupadd --force --system kvm
sudo usermod -aG kvm "$USER"

LAZYGIT_VERSION=$(get_github_release_version "https://github.com/jesseduffield/lazygit/releases/latest")
curl --fail -L "https://github.com/jesseduffield/lazygit/releases/latest/download/lazygit_${LAZYGIT_VERSION}_Linux_$ARCH.tar.gz" |
  tar -xzO lazygit \
    >"$HOME"/.local/bin/lazygit && chmod ug+x "$HOME"/.local/bin/lazygit

OPENLENS_VERSION=$(get_github_release_version "https://github.com/MuhammedKalkan/OpenLens/releases/latest")
install_package "https://github.com/MuhammedKalkan/OpenLens/releases/download/v$OPENLENS_VERSION/OpenLens-$OPENLENS_VERSION.$DPKG_ARCH.deb"

GIT_CRED_MGR_VERSION=$(get_github_release_version "https://github.com/git-ecosystem/git-credential-manager/releases/latest")
install_package "https://github.com/git-ecosystem/git-credential-manager/releases/download/v$GIT_CRED_MGR_VERSION/gcm-linux-$SHORT_ARCH-$GIT_CRED_MGR_VERSION.deb"

# github copilot desktop app - https://github.com/features/ai/github-app
# .deb, not AppImage: AppImage forces GDK_BACKEND=x11, breaking Wayland (github/app#3060).
# No official apt repo yet (github/app#3068), so re-run this script to upgrade.
install_package "https://github.com/github/app/releases/latest/download/GitHub-Copilot-linux-$SHORT_ARCH.deb"

# discord doesn't have an apt repo, so install each time this script is run to get latest
# note: there *is* this third party option: https://github.com/palfrey/discord-apt
if [ "$DPKG_ARCH" = "amd64" ]; then
  install_package "https://discord.com/api/download?platform=linux&format=deb"
fi

if [ "$DPKG_ARCH" = "amd64" ] && ! which bcompare >/dev/null; then
  install_package "https://www.scootersoftware.com/files/bcompare-5.1.6.31527_$DPKG_ARCH.deb"
fi

install_package "https://download.teamviewer.com/download/linux/teamviewer_$DPKG_ARCH.deb"

RUSTDESK_VERSION=$(get_github_release_version "https://github.com/rustdesk/rustdesk/releases/latest")
install_package "https://github.com/rustdesk/rustdesk/releases/download/$RUSTDESK_VERSION/rustdesk-$RUSTDESK_VERSION-$RAW_ARCH.deb"

if ! which obsidian >/dev/null; then
  OBSIDIAN_VERSION=1.13.7
  case "$DPKG_ARCH" in
    amd64)
      OBSIDIAN_ASSET_SUFFIX=""
      ;;
    arm64)
      OBSIDIAN_ASSET_SUFFIX="-arm64"
      ;;
    *)
      echo "Unsupported Debian architecture for Obsidian: $DPKG_ARCH" >&2
      exit 1
      ;;
  esac
  sudo curl --fail --location \
    "https://github.com/obsidianmd/obsidian-releases/releases/download/v$OBSIDIAN_VERSION/Obsidian-$OBSIDIAN_VERSION$OBSIDIAN_ASSET_SUFFIX.AppImage" \
    --output /usr/local/bin/obsidian
  sudo chmod +x /usr/local/bin/obsidian
fi

if ! which cursor >/dev/null; then
  install_package https://api2.cursor.sh/updates/download/golden/linux-${SHORT_ARCH}-deb/cursor/2.4
fi

GITKRAKEN_PACKAGE_ARCH="$DPKG_ARCH"
if [ "$DPKG_ARCH" = "arm64" ]; then
  GITKRAKEN_PACKAGE_ARCH="$RAW_ARCH"
fi

if ! which gitkraken >/dev/null; then
  install_package "https://api.gitkraken.dev/releases/production/linux/${SHORT_ARCH}/active/gitkraken-${GITKRAKEN_PACKAGE_ARCH}.deb"
fi

RPI_IMAGER_VERSION=$(get_github_release_version "https://github.com/raspberrypi/rpi-imager/releases/latest")
install_package "https://github.com/raspberrypi/rpi-imager/releases/download/v${RPI_IMAGER_VERSION}/rpi-imager_${RPI_IMAGER_VERSION}-1_${DPKG_ARCH}.deb"

TOOLBOX_VERSION=3.7.2.87231
TOOLBOX_INSTALL_DIR="$HOME/.local/share/jetbrains-toolbox/$TOOLBOX_VERSION"

case "$DPKG_ARCH" in
  amd64)
    TOOLBOX_URL="https://download.jetbrains.com/toolbox/jetbrains-toolbox-$TOOLBOX_VERSION.tar.gz"
    ;;
  arm64)
    TOOLBOX_URL="https://download.jetbrains.com/toolbox/jetbrains-toolbox-$TOOLBOX_VERSION-arm64.tar.gz"
    ;;
  *)
    echo "Unsupported Debian architecture for JetBrains Toolbox: $DPKG_ARCH" >&2
    exit 1
    ;;
esac

if ! which jetbrains-toolbox >/dev/null; then
  mkdir --parents "$TOOLBOX_INSTALL_DIR"
  wget --fail --location --output-document=- "$TOOLBOX_URL" |
    tar --extract --gzip --directory="$TOOLBOX_INSTALL_DIR" --strip-components=1
  ln --symbolic --force --no-dereference \
    "$TOOLBOX_INSTALL_DIR/bin/jetbrains-toolbox" \
    "$HOME/.local/bin/jetbrains-toolbox"
fi

if [ "$DPKG_ARCH" = "amd64" ] && ! which steam >/dev/null; then
  install_package https://cdn.fastly.steamstatic.com/client/installer/steam.deb
fi

if ! which google-chrome >/dev/null; then
  # remove token file for clean install
  sudo rm /etc/default/google-chrome
  install_package https://dl.google.com/linux/direct/google-chrome-stable_current_${DPKG_ARCH}.deb
fi

sudo curl --fail -L https://github.com/neovim/neovim/releases/latest/download/nvim-linux-$ARCH.appimage --output /usr/local/bin/nvim
sudo chmod +x /usr/local/bin/nvim

if [ "$DPKG_ARCH" = "amd64" ]; then
  sudo curl --fail -L https://s3.amazonaws.com/outline-releases/manager/linux/stable/Outline-Manager.AppImage --output /usr/local/bin/Outline-Manager
  sudo chmod +x /usr/local/bin/Outline-Manager
fi

# install apps
sudo apt -y install vlc
if [ "$DPKG_ARCH" = "amd64" ]; then
  sudo apt -y install signal-desktop
fi

# install image packages
sudo apt -y install \
  ffmpeg imagemagick libimage-exiftool-perl pngquant

# install java packages
sudo apt -y install \
  default-jdk

# install networking packages
sudo apt -y install avahi-daemon samba \
  tailscale \
  winbind

# install db packages
sudo apt -y install libpq-dev postgresql-client

# install python packages
sudo apt -y install \
  python3-dev python3-pip python3-venv python-is-python3

# install ruby packages
sudo apt -y install \
  ruby-dev

#------------------------------ enable systemd user session in WSL

if [[ -n "$WSL_DISTRO_NAME" ]]; then
  loginctl enable-linger "$USER"
fi

#------------------------------ set up rclone systemd service

mkdir -p "$HOME"/.config/systemd/user
mkdir -p "$HOME/Google.Drive"
cat <<'EOF' >"$HOME"/.config/systemd/user/rclone-gdrive.service
[Unit]
Description=Rclone mount for Google Drive (gdrive remote)
AssertPathIsDirectory=%h/Google.Drive
After=network-online.target

[Service]
Type=notify
ExecStart=/usr/bin/rclone mount gdrive: %h/Google.Drive \
    --vfs-cache-mode writes \
    --dir-cache-time 48h \
    --vfs-read-chunk-size 32M \
    --vfs-read-chunk-size-limit off
ExecStop=/bin/fusermount -u %h/Google.Drive
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
# Note: rclone must be configured manually first via `rclone config` (OAuth browser flow)
# Name the remote "gdrive", type "drive", full access scope. Then start with:
#   systemctl --user start rclone-gdrive.service
systemctl --user enable rclone-gdrive.service

#------------------------------ power profile auto-switching (AC/battery)

if [ -x /usr/bin/powerprofilesctl ]; then
  cat <<'EOF' | sudo tee /etc/udev/rules.d/99-power-profile-switch.rules >/dev/null
# AC plugged in
SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ENV{POWER_SUPPLY_ONLINE}=="1", ACTION=="change", RUN+="/usr/bin/powerprofilesctl set balanced"

# On battery
SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ENV{POWER_SUPPLY_ONLINE}=="0", ACTION=="change", RUN+="/usr/bin/powerprofilesctl set power-saver"
EOF
  sudo udevadm control --reload-rules
  sudo udevadm trigger --subsystem-match=power_supply
else
  echo "powerprofilesctl not found; skipping power profile auto-switching udev rule"
fi

echo "--------------------------------------------------"
echo "Successfully installed all Linux packages!"
echo "--------------------------------------------------"
