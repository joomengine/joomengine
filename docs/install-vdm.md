# JoomEngine on the VDM package feeds

The [JoomEngine package page](https://get.vastdevelopmentmethod.com/assets/install.html?owner=joomengine)
lists packages available after the first successful stable publication. The desktop
package is named `joomengine`. The initial targets are Debian 13 (amd64),
Fedora 44 (x86_64), and Arch Linux (x86_64).

Use the GitHub release notes to confirm the reviewed fingerprint for your package
format before trusting a repository key. The first publication still needs
maintainer review of those fingerprints and installation from the live feeds.
[GitHub releases](https://github.com/joomengine/joomengine/releases)

Set the public registry URL in your shell:

```sh
feed=https://get.vastdevelopmentmethod.com/api/packages/joomengine
```

## Debian 13

Download the key and compare its primary fingerprint with the reviewed Debian
fingerprint. Continue with registration only after they match.

```sh
curl --fail --silent --show-error "$feed/debian/repository.key" -o vdm-joomengine-debian.asc
gpg --show-keys --with-fingerprint vdm-joomengine-debian.asc
```

```sh
sudo install -d -m 0755 /etc/apt/keyrings
sudo install -m 0644 vdm-joomengine-debian.asc /etc/apt/keyrings/vdm-joomengine.asc
sudo tee /etc/apt/sources.list.d/vdm-joomengine-trixie.sources >/dev/null <<EOF_APT
Types: deb
URIs: $feed/debian
Suites: trixie
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/vdm-joomengine.asc
EOF_APT
sudo apt update
apt-cache policy joomengine
sudo apt install joomengine
```

Upgrade with `sudo apt update && sudo apt install --only-upgrade joomengine`.
Remove with `sudo apt remove joomengine`.

## Fedora 44

Compare the primary fingerprint with the reviewed RPM fingerprint before installing
the key. Both the packages and repository metadata are signature checked.

```sh
curl --fail --silent --show-error "$feed/rpm/repository.key" -o vdm-joomengine-rpm.asc
gpg --show-keys --with-fingerprint vdm-joomengine-rpm.asc
```

```sh
sudo install -m 0644 vdm-joomengine-rpm.asc /etc/pki/rpm-gpg/RPM-GPG-KEY-vdm-joomengine
sudo tee /etc/yum.repos.d/vdm-joomengine.repo >/dev/null <<EOF_RPM
[vdm-joomengine]
name=JoomEngine for Fedora 44
baseurl=$feed/rpm/fedora44
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-vdm-joomengine
EOF_RPM
sudo dnf install joomengine
```

Upgrade with `sudo dnf upgrade joomengine`. Remove with `sudo dnf remove joomengine`.

## Arch Linux

Compare the primary fingerprint with the reviewed Arch fingerprint. Add and locally
sign the key after it matches.

```sh
curl --fail --silent --show-error "$feed/arch/repository.key" -o vdm-joomengine-arch.asc
gpg --show-keys --with-fingerprint vdm-joomengine-arch.asc
```

```sh
fingerprint=$(gpg --show-keys --with-colons vdm-joomengine-arch.asc | awk -F: '$1 == "fpr" { print $10; exit }')
sudo pacman-key --add vdm-joomengine-arch.asc
sudo pacman-key --lsign-key "$fingerprint"
sudoedit /etc/pacman.conf
```

Add this section once:

```ini
[vdm-joomengine]
SigLevel = Required
Server = https://get.vastdevelopmentmethod.com/api/packages/joomengine/arch/stable/$arch
```

Install with `sudo pacman -Syu vdm-joomengine/joomengine`. Upgrade with
`sudo pacman -Syu`. Remove with `sudo pacman -R joomengine`.

## Release configuration

Set the HTTPS origin in `VDM_PACKAGES_URL`, the Gitea publishing username in
`VDM_PACKAGES_USE`, and the package-write token in `VDM_PACKAGES_TOKE`. Protect the
`vdm-packages` environment for approved stable version tags. Record the reviewed
public key fingerprints as repository or organization variables in `VDM_PACKAGES_DEB_FINGERPRINT`,
`VDM_PACKAGES_RPM_FINGERPRINT`, and `VDM_PACKAGES_ARCH_FINGERPRINT` and in the
GitHub release notes.

Set up the feed before cutting the first release that uses it. The GitHub stable
release waits for registry verification once the URL and all three fingerprint
variables are set. This
lets the GitHub release serve the exact signed RPM bytes available from the feed.
Start with a new stable version so previously released files remain immutable.
