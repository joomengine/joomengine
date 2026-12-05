#!/usr/bin/env bash
# Install from the public feed in a clean target container, then launch the installed desktop.
set -euo pipefail
export LC_ALL=C DEBIAN_FRONTEND=noninteractive
origin=${VDM_PACKAGES_URL%/}
[[ $origin =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]]
feed="$origin/api/packages/joomengine"
version=$(cat /checkout/VERSION)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
chmod 0755 "$work"
mkdir "$work/cache"

fetch_key() {
    local format=$1 expected actual
    expected=$(awk -v format="$format" '$1 == format {print $2}' /checkout/.github/vdm-package-fingerprints)
    curl --fail --silent --show-error --retry 3 --proto '=https' \
        "$feed/$format/repository.key" -o "$work/key.asc"
    actual=$(gpg --batch --with-colons --show-keys "$work/key.asc" |
        awk -F: '$1 == "pub" {primary=1} $1 == "fpr" && primary {print $10; primary=0}')
    [[ $expected =~ ^([A-F0-9]{40}|[A-F0-9]{64})$ && $actual == "$expected" ]] || {
        echo "Unexpected $format key fingerprint: $actual" >&2
        return 1
    }
}

case "${1:?target distribution required}" in
    debian)
        apt-get -o Acquire::Retries=3 update
        apt-get install -y --no-install-recommends ca-certificates curl gnupg dbus-daemon \
            xvfb xauth xdotool x11-utils fonts-dejavu-core
        fetch_key debian
        install -Dm644 "$work/key.asc" /etc/apt/keyrings/vdm-joomengine.asc
        cat >/etc/apt/sources.list.d/vdm-joomengine.sources <<EOF
Types: deb
URIs: $feed/debian
Suites: trixie
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/vdm-joomengine.asc
EOF
        apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update
        apt-cache policy joomengine
        [[ $(apt-get --print-uris download joomengine) == "'$feed/debian/pool/trixie/main/"* ]]
        # Keep the package outside the image's default APT cache cleanup hook.
        apt-get -o "Dir::Cache::archives=$work/cache" -o APT::Keep-Downloaded-Packages=true \
            install -y --no-install-recommends joomengine
        [[ $(dpkg-query -W -f='${Version} ${Architecture}' joomengine) == "$version-1 amd64" ]]
        filename="joomengine_${version}-1_amd64.deb"
        ;;
    fedora)
        dnf install -y /usr/bin/curl diffutils findutils gnupg2 dbus-daemon dbus-tools xorg-x11-server-Xvfb \
            xorg-x11-xauth xdotool /usr/bin/xprop dejavu-sans-fonts shadow-utils util-linux
        fetch_key rpm
        install -Dm644 "$work/key.asc" /etc/pki/rpm-gpg/RPM-GPG-KEY-vdm-joomengine
        cat >/etc/yum.repos.d/vdm-joomengine.repo <<EOF
[vdm-joomengine]
name=JoomEngine for Fedora 44
baseurl=$feed/rpm/fedora44
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-vdm-joomengine
EOF
        dnf -y --setopt="system_cachedir=$work/cache" --setopt=keepcache=true \
            install --from-repo=vdm-joomengine joomengine
        [[ $(rpm -q --qf '%{VERSION}-%{RELEASE} %{ARCH}' joomengine) == "$version-1.fc44 x86_64" ]]
        filename="joomengine-${version}-1.fc44.x86_64.rpm"
        ;;
    arch)
        pacman -Syu --noconfirm --needed curl gnupg dbus xorg-server-xvfb xorg-xauth xdotool ttf-dejavu
        fetch_key arch
        pacman-key --init
        pacman-key --add "$work/key.asc"
        pacman-key --lsign-key "$(awk '$1 == "arch" {print $2}' /checkout/.github/vdm-package-fingerprints)"
        cat >>/etc/pacman.conf <<EOF

[vdm-joomengine]
SigLevel = Required
Server = $feed/arch/stable/\$arch
EOF
        pacman -Syu --noconfirm --cachedir "$work/cache" vdm-joomengine/joomengine
        [[ $(pacman -Q joomengine) == "joomengine $version-1" ]]
        filename="joomengine-${version}-1-x86_64.pkg.tar.zst"
        ;;
    *) echo "Unknown target distribution: $1" >&2; exit 2 ;;
esac

# Check the copy downloaded by the package manager against the attested release artifact.
download=$(find "$work/cache" -type f -name "$filename")
[[ -f $download ]] || { echo "Expected one cached copy of $filename under $work/cache" >&2; exit 1; }
cmp "/verified/$filename" "$download"
sha256sum "$download"
if [[ ! -s /etc/machine-id ]]; then
    dbus-uuidgen > /etc/machine-id
fi
useradd --create-home desktop
install -d -m 0700 -o desktop -g desktop /tmp/desktop-runtime
cd /tmp
runuser -u desktop -- env HOME=/home/desktop XDG_RUNTIME_DIR=/tmp/desktop-runtime \
    dbus-run-session -- xvfb-run -a /checkout/scripts/check-linux-window.sh /usr/bin/joomengine
