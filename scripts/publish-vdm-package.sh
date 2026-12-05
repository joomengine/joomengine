#!/usr/bin/env bash
# Upload once and return the anonymously downloaded native package.
set +x
set -euo pipefail
umask 077

[[ $# == 6 ]] || { echo 'Usage: publish-vdm-package.sh ASSET UPLOAD_PATH DOWNLOAD_PATH KEY_PATH FINGERPRINT OUTPUT_DIR' >&2; exit 2; }
asset=$1 upload=$2 download=$3 key=$4 fingerprint=$5 output=$6
: "${VDM_PACKAGES_URL:?Gitea HTTPS origin required}" "${VDM_PACKAGES_USER:?Gitea publishing username required}" "${VDM_PACKAGES_TOKEN:?Gitea package write token required}"
origin=${VDM_PACKAGES_URL%/}
[[ $origin =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || { echo 'VDM_PACKAGES_URL must be an HTTPS origin' >&2; exit 1; }
[[ -f $asset && ! -L $asset ]] || { echo "Missing release package: $asset" >&2; exit 1; }
[[ $fingerprint =~ ^([A-F0-9]{40}|[A-F0-9]{64})$ ]] || { echo "Missing reviewed fingerprint for $key" >&2; exit 1; }
case "$key" in
    debian/repository.key|rpm/repository.key|arch/repository.key) ;;
    *) echo "Unknown registry signing key: $key" >&2; exit 1 ;;
esac
registry="$origin/api/packages/joomengine"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl_args=(--disable --silent --show-error --proto '=https' --connect-timeout 15 --max-time 180)
public=(curl "${curl_args[@]}" --location --proto-redir '=https' --retry 2 --retry-max-time 45)
"${public[@]}" --fail --output "$work/key" "$registry/$key"
mkdir -m 700 "$work/gnupg"
actual=$(gpg --homedir "$work/gnupg" --batch --with-colons --show-keys "$work/key" |
    awk -F: '$1 == "pub" { primary=1 } $1 == "fpr" && primary { print $10; primary=0 }')
[[ $actual == "$fingerprint" ]] || { echo "Signing key changed: $key" >&2; exit 1; }

fetch() {
    "${public[@]}" --output "$work/package" --write-out '%{http_code}' "$registry/$download"
}
status=$(fetch)
case "$status" in
    200) ;;
    404)
        upload_status=$(curl "${curl_args[@]}" --user "$VDM_PACKAGES_USER:$VDM_PACKAGES_TOKEN" \
            --upload-file "$asset" --output /dev/null --write-out '%{http_code}' "$registry/$upload") || upload_status=000
        case "$upload_status" in
            201|409|000|5??) ;;
            *) echo "Upload failed (HTTP $upload_status): $upload" >&2; exit 1 ;;
        esac
        for delay in 0 1 2 4 8; do
            if ((delay)); then sleep "$delay"; fi
            status=$(fetch) || status=000
            case "$status" in
                200) break ;;
                404|000|5??) ;;
                *) break ;;
            esac
        done
        ;;
esac
[[ $status == 200 ]] || { echo "Anonymous download failed (HTTP $status): $download" >&2; exit 1; }
case "$key" in
    rpm/*)
        # RPM signing changes the signature header. Compare the lead, main header
        # and entire payload before trusting the registry copy.
        python3 - "$asset" "$work/package" <<'PY'
import hashlib
import struct
import sys

def content(path):
    with open(path, "rb") as file:
        lead = file.read(96)
        magic, count, size = struct.unpack(">8sII", file.read(16))
        if lead[:4] != b"\xed\xab\xee\xdb" or magic != b"\x8e\xad\xe8\x01\0\0\0\0":
            raise ValueError("Invalid RPM header")
        signature_size = 16 + 16 * count + size
        file.seek(96 + (signature_size + 7) // 8 * 8)
        if file.read(4) != b"\x8e\xad\xe8\x01":
            raise ValueError("Missing RPM main header")
        file.seek(-4, 1)
        return lead, hashlib.file_digest(file, "sha256").digest()

if content(sys.argv[1]) != content(sys.argv[2]):
    sys.exit("Registry RPM main header or payload differs from the tested build")
PY
        mkdir "$work/rpmdb"
        rpmkeys --dbpath "$work/rpmdb" --import "$work/key"
        rpmkeys --dbpath "$work/rpmdb" --checksig "$work/package" | tee "$work/rpm-result"
        grep -q 'signatures OK' "$work/rpm-result"
        ;;
    arch/*)
        cmp "$asset" "$work/package"
        "${public[@]}" --fail --output "$work/package.sig" "$registry/$download.sig"
        gpg --homedir "$work/gnupg" --batch --dearmor --output "$work/registry.gpg" "$work/key"
        gpg --homedir "$work/gnupg" --batch --no-default-keyring --keyring "$work/registry.gpg" \
            --verify "$work/package.sig" "$work/package"
        ;;
    *) cmp "$asset" "$work/package" ;;
esac
mkdir -p "$output"
name=${asset##*/}
mv -- "$work/package" "$output/$name"
digest=$(sha256sum "$output/$name")
printf '%s  %s\n' "${digest%% *}" "$registry/$download"
if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
    printf -- '- [%s](%s) · SHA-256 %s\n' "$name" "$registry/$download" "${digest%% *}" >>"$GITHUB_STEP_SUMMARY"
fi
