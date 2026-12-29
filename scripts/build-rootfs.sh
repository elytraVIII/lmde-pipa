#!/usr/bin/env bash
set -euo pipefail

# Builds a Debian 13 (Trixie) ARM64 rootfs with Cinnamon + Linux Mint (LMDE 7 "Gigi")
# arch:all packages, using kernel modules, firmware, and boot.img from pipa-alarm.
#
# Must be run as root on an arm64 Linux host (e.g. GitHub Actions ubuntu-24.04-arm).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
PIPA_BASE_REPO="${PIPA_BASE_REPO:-maakiopus/pipa-alarm}"
PIPA_RELEASE_TAG="${PIPA_RELEASE_TAG:-latest}"
DEBIAN_SUITE="${DEBIAN_SUITE:-trixie}"
ROOTFS_SIZE="${ROOTFS_SIZE:-12G}"
DEFAULT_USER="${DEFAULT_USER:-mint}"
DEFAULT_PASSWORD="${DEFAULT_PASSWORD:-mint}"
AUTO_LOGIN="${AUTO_LOGIN:-1}"

if [[ "$EUID" -ne 0 ]]; then
  echo "ERROR: Must be run as root." >&2
  exit 1
fi

mkdir -p "$WORK_DIR/base" "$WORK_DIR/logs" "$WORK_DIR/mnt-pipa" "$WORK_DIR/mnt-debian"

ROOTFS_IMG="$WORK_DIR/lmde-pipa-rootfs.img"
MNT_PIPA="$WORK_DIR/mnt-pipa"
MNT_DEB="$WORK_DIR/mnt-debian"

cleanup() {
  set +e
  for t in "$MNT_DEB/dev/pts" "$MNT_DEB/dev" "$MNT_DEB/proc" "$MNT_DEB/sys" "$MNT_DEB" "$MNT_PIPA"; do
    mountpoint -q "$t" && umount -lf "$t"
  done
}
trap cleanup EXIT

# 1. Fetch boot.img + pipa-alarm rootfs to extract matched kernel modules & firmware
if [[ "$PIPA_RELEASE_TAG" == "latest" ]]; then
  API_URL="https://api.github.com/repos/${PIPA_BASE_REPO}/releases/latest"
else
  API_URL="https://api.github.com/repos/${PIPA_BASE_REPO}/releases/tags/${PIPA_RELEASE_TAG}"
fi
echo "==> Fetching release metadata from $API_URL"
RELEASE_JSON="$WORK_DIR/base/release.json"
curl -fsSL -H "Accept: application/vnd.github+json" ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "$API_URL" > "$RELEASE_JSON"

BOOT_URL="$(jq -r '.assets[] | select(.name | test("^boot\\.img$")) | .browser_download_url' "$RELEASE_JSON" | head -n1)"
ROOTFS_URL="$(jq -r '.assets[] | select(.name | test("^rootfs\\.img\\.zst$")) | .browser_download_url' "$RELEASE_JSON" | head -n1)"

[[ -n "$BOOT_URL" && "$BOOT_URL" != "null" ]] || { echo "ERROR: boot.img not found in $PIPA_BASE_REPO" >&2; exit 1; }
[[ -n "$ROOTFS_URL" && "$ROOTFS_URL" != "null" ]] || { echo "ERROR: rootfs.img.zst not found in $PIPA_BASE_REPO" >&2; exit 1; }

echo "==> Downloading boot.img and pipa-alarm rootfs.img.zst"
curl -fL --retry 3 -o "$WORK_DIR/base/boot.img" "$BOOT_URL"
curl -fL --retry 3 -o "$WORK_DIR/base/pipa-rootfs.img.zst" "$ROOTFS_URL"
zstd -d -f --no-progress -o "$WORK_DIR/base/pipa-rootfs.img" "$WORK_DIR/base/pipa-rootfs.img.zst"

# 2. Create ext4 rootfs labeled 'arch_rootfs' to match pipa-alarm boot.img cmdline
echo "==> Creating ${ROOTFS_SIZE} ext4 image labeled arch_rootfs"
rm -f "$ROOTFS_IMG"
truncate -s "$ROOTFS_SIZE" "$ROOTFS_IMG"
mkfs.ext4 -F -L arch_rootfs "$ROOTFS_IMG"

mount -o loop "$ROOTFS_IMG" "$MNT_DEB"
mount -o loop,ro "$WORK_DIR/base/pipa-rootfs.img" "$MNT_PIPA"

# 3. Bootstrap Debian 13 (Trixie) ARM64
echo "==> Running debootstrap (${DEBIAN_SUITE} arm64)..."
debootstrap --arch=arm64 --components=main,contrib,non-free,non-free-firmware \
  "$DEBIAN_SUITE" "$MNT_DEB" https://deb.debian.org/debian

# 4. Copy pipa kernel modules, firmware, and ALSA UCM configs from pipa-alarm
echo "==> Copying pipa kernel modules, firmware, and ALSA UCM files..."
mkdir -p "$MNT_DEB/lib/modules" "$MNT_DEB/lib/firmware"
cp -a "$MNT_PIPA/usr/lib/modules/." "$MNT_DEB/lib/modules/" 2>/dev/null || cp -a "$MNT_PIPA/lib/modules/." "$MNT_DEB/lib/modules/"
cp -a "$MNT_PIPA/usr/lib/firmware/." "$MNT_DEB/lib/firmware/" 2>/dev/null || cp -a "$MNT_PIPA/lib/firmware/." "$MNT_DEB/lib/firmware/"
if [[ -d "$MNT_PIPA/usr/share/alsa/ucm2" ]]; then
  mkdir -p "$MNT_DEB/usr/share/alsa/ucm2"
  cp -a "$MNT_PIPA/usr/share/alsa/ucm2/." "$MNT_DEB/usr/share/alsa/ucm2/"
fi
umount "$MNT_PIPA"

# 5. Configure mounts and copy repo configs into chroot
mount --bind /proc "$MNT_DEB/proc"
mount --bind /sys "$MNT_DEB/sys"
mount --bind /dev "$MNT_DEB/dev"
mount --bind /dev/pts "$MNT_DEB/dev/pts"
cp -L /etc/resolv.conf "$MNT_DEB/etc/resolv.conf"

mkdir -p "$MNT_DEB/tmp/lmde-pipa"
cp -f "$REPO_ROOT/config/linuxmint-gigi.list" "$MNT_DEB/tmp/lmde-pipa/"
cp -f "$REPO_ROOT/config/linuxmint-pinning.pref" "$MNT_DEB/tmp/lmde-pipa/"
cp -f "$REPO_ROOT/packages/debian-packages.txt" "$MNT_DEB/tmp/lmde-pipa/"
cp -f "$REPO_ROOT/packages/mint-packages.txt" "$MNT_DEB/tmp/lmde-pipa/"

echo "==> Entering Debian chroot to install Cinnamon + Linux Mint packages..."
chroot "$MNT_DEB" /usr/bin/env \
  DEBIAN_FRONTEND=noninteractive \
  DEBIAN_SUITE="$DEBIAN_SUITE" \
  DEFAULT_USER="$DEFAULT_USER" \
  DEFAULT_PASSWORD="$DEFAULT_PASSWORD" \
  AUTO_LOGIN="$AUTO_LOGIN" \
  /bin/bash -euo pipefail -s <<'CHROOT_EOF'
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

cat > /etc/apt/sources.list <<SOURCES_EOF
deb https://deb.debian.org/debian ${DEBIAN_SUITE} main contrib non-free non-free-firmware
deb https://deb.debian.org/debian ${DEBIAN_SUITE}-updates main contrib non-free non-free-firmware
deb https://security.debian.org/debian-security ${DEBIAN_SUITE}-security main contrib non-free non-free-firmware
SOURCES_EOF

apt-get update
apt-get install -y --no-install-recommends ca-certificates curl gnupg

# Install Debian Cinnamon + core tablet packages
MISSING_LOG=/tmp/lmde-pipa/missing-packages.txt
INSTALLED_LOG=/tmp/lmde-pipa/installed-packages.txt
: > "$MISSING_LOG"
: > "$INSTALLED_LOG"

strip_pkgs() {
  sed -e 's/#.*$//' -e '/^[[:space:]]*$/d' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$1"
}

mapfile -t DEB_PKGS < <(strip_pkgs /tmp/lmde-pipa/debian-packages.txt)
echo "[chroot] Installing ${#DEB_PKGS[@]} Debian ARM64 packages..."
if apt-get install -y "${DEB_PKGS[@]}"; then
  printf '%s\n' "${DEB_PKGS[@]}" >> "$INSTALLED_LOG"
else
  for p in "${DEB_PKGS[@]}"; do
    if apt-get install -y "$p"; then
      echo "$p" >> "$INSTALLED_LOG"
    else
      echo "$p (debian failed)" >> "$MISSING_LOG"
    fi
  done
fi

# Add Linux Mint LMDE 7 ("Gigi") repo with pinning and keyring
cp -f /tmp/lmde-pipa/linuxmint-gigi.list /etc/apt/sources.list.d/linuxmint-gigi.list
cp -f /tmp/lmde-pipa/linuxmint-pinning.pref /etc/apt/preferences.d/linuxmint-gigi.pref

# Fetch Linux Mint archive keyring directly (no hardcoded key fingerprint guessing)
if apt-get -o Acquire::AllowInsecureRepositories=true update; then
  apt-get -o Acquire::AllowInsecureRepositories=true install -y --allow-unauthenticated linuxmint-keyring || true
  apt-get update || true
fi

mapfile -t MINT_PKGS < <(strip_pkgs /tmp/lmde-pipa/mint-packages.txt)
echo "[chroot] Installing available Linux Mint packages (${#MINT_PKGS[@]} candidates)..."
for p in "${MINT_PKGS[@]}"; do
  if apt-get install -y "$p"; then
    echo "$p" >> "$INSTALLED_LOG"
  else
    echo "[chroot] WARNING: Skipping Mint package (not available/compatible on arm64): $p"
    echo "$p (mint unavailable)" >> "$MISSING_LOG"
  fi
done

# Configure hostname and fstab
echo "lmde-pipa" > /etc/hostname
cat > /etc/fstab <<'FSTAB_EOF'
LABEL=arch_rootfs  /  ext4  defaults,noatime  0  1
FSTAB_EOF

# Create default user
if ! id -u "$DEFAULT_USER" >/dev/null 2>&1; then
  useradd -m -G sudo,video,audio,input,render,plugdev,netdev -s /bin/bash "$DEFAULT_USER"
  echo "${DEFAULT_USER}:${DEFAULT_PASSWORD}" | chpasswd
fi

# Configure LightDM slick-greeter (+ optional auto-login into Cinnamon)
if [[ -d /etc/lightdm ]]; then
  mkdir -p /etc/lightdm/lightdm.conf.d
  if [[ "$AUTO_LOGIN" == "1" ]]; then
    cat > /etc/lightdm/lightdm.conf.d/50-autologin.conf <<LDM_EOF
[Seat:*]
autologin-user=${DEFAULT_USER}
autologin-user-timeout=0
user-session=cinnamon
greeter-session=slick-greeter
LDM_EOF
  else
    cat > /etc/lightdm/lightdm.conf.d/50-greeter.conf <<LDM_EOF
[Seat:*]
user-session=cinnamon
greeter-session=slick-greeter
LDM_EOF
  fi
fi

# Enable core services
for svc in NetworkManager bluetooth iio-sensor-proxy lightdm; do
  systemctl enable "$svc" || true
done

dpkg -l > /tmp/lmde-pipa/dpkg-l.txt || true
apt-get clean
rm -rf /var/lib/apt/lists/*
CHROOT_EOF

for f in missing-packages.txt installed-packages.txt dpkg-l.txt; do
  [[ -f "$MNT_DEB/tmp/lmde-pipa/$f" ]] && cp -f "$MNT_DEB/tmp/lmde-pipa/$f" "$WORK_DIR/logs/$f"
done
rm -rf "$MNT_DEB/tmp/lmde-pipa"
echo "==> Rootfs build complete."
