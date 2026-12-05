#!/usr/bin/env bash
# Each scenario runs in a fresh target distribution with an unprivileged desktop user.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
distro=$1
scenario=$2
version=$(cat /checkout/VERSION)
case "$distro" in
    debian)
        apt-get -o Acquire::Retries=3 update
        apt-get -o Acquire::Retries=3 install -y --no-install-recommends \
            dbus-daemon xvfb xauth xdotool x11-utils fonts-dejavu-core python3
        ;;
    arch)
        pacman -Syu --noconfirm --needed dbus xorg-server-xvfb xorg-xauth xdotool xorg-xprop ttf-dejavu python
        ;;
    fedora)
        dnf install -y python3 dbus-daemon dbus-tools xorg-x11-server-Xvfb \
            xorg-x11-xauth xdotool /usr/bin/xprop dejavu-sans-fonts shadow-utils util-linux
        ;;
    *) exit 2 ;;
esac

install_package() {
    local packages=$1 expected=$2 installed
    case "$distro" in
        debian)
            apt-get -o Acquire::Retries=3 install -y --no-install-recommends "$packages"/*.deb
            installed=$(dpkg-query -W -f='${Version}' joomengine)
            ;;
        arch)
            pacman -U --noconfirm "$packages"/*.pkg.tar.zst
            pacman -Qkk joomengine
            installed=$(pacman -Q joomengine)
            installed=${installed#joomengine }
            ;;
        fedora)
            dnf install -y "$packages"/*.rpm
            rpm -V joomengine
            installed=$(rpm -q --qf '%{VERSION}-%{RELEASE}' joomengine)
            expected+=.fc44
            ;;
    esac
    echo "Installed joomengine $installed (expected $expected)"
    [[ "$installed" == "$expected" ]]
    test -x /usr/bin/joomengine
    test -f /usr/share/applications/org.joomengine.app.desktop
    test -f /usr/share/icons/hicolor/512x512/apps/org.joomengine.app.png
    test -f /usr/share/metainfo/org.joomengine.app.metainfo.xml
}

if [[ ! -s /etc/machine-id ]]; then
    dbus-uuidgen > /etc/machine-id
fi
useradd --create-home desktop
install -d -m 0700 -o desktop -g desktop /tmp/desktop-runtime
cd /tmp
desktop_session() {
    runuser -u desktop -- env HOME=/home/desktop XDG_DATA_HOME=/home/desktop/.local/share \
        XDG_RUNTIME_DIR=/tmp/desktop-runtime dbus-run-session -- xvfb-run -a "$@"
}

case "$scenario" in
    clean)
        install_package /out/packages "$version-1"
        desktop_session /checkout/scripts/check-linux-window.sh /usr/bin/joomengine
        ;;
    upgrade)
        install_package /out/previous 0.2.0-1
        desktop_session /checkout/scripts/check-linux-window.sh /usr/bin/joomengine
        desktop_session python3 /checkout/test/native_upgrade.py prepare
        install_package /out/packages "$version-1"
        desktop_session /checkout/scripts/check-linux-window.sh /usr/bin/joomengine
        desktop_session python3 /checkout/test/native_upgrade.py restore
        ;;
    *) exit 2 ;;
esac
