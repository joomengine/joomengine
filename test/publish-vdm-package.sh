#!/usr/bin/env bash
# Exercise the release publisher without production credentials or network access.
set -euo pipefail
publisher=$(realpath "$(dirname "$0")/../scripts/publish-vdm-package.sh")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -m 700 bin registry
# This public key and its detached signature cover the single fixture line below.
fingerprint=5FC09D78BCED4754965A5A90F5B02622BF9F35C6
cat > registry/repository.key <<'KEY'
-----BEGIN PGP PUBLIC KEY BLOCK-----

xjMEZ3SFgBYJKwYBBAHaRw8BAQdAZd9JBLO0CCzIMalAcl+t6hwYDLsW2oU79SSR
PQmIFB3NGUpvb21FbmdpbmUgcHVibGlzaGVyIHRlc3TCfgQTFggAJgUCZ3SFgAIb
AgIVCAIeARYhBF/AnXi87UdUllpakPWwJiK/nzXGAAoJEPWwJiK/nzXG16ABAJ+T
TXM2zuWcB0y0XAkqHDJ16HUYgdBBSEH8aln9JnJQAQDmM1fsIVNM3+KyNvyYykyK
cbEOVT1HZKNymNutxP4rDA==
=UwoU
-----END PGP PUBLIC KEY BLOCK-----
KEY
cat > registry/package.sig <<'SIGNATURE'
-----BEGIN PGP SIGNATURE-----

wnUEABYIAB0FAmd0hYAWIQRfwJ14vO1HVJZaWpD1sCYiv581xgAKCRD1sCYiv581
xkETAPsGkF4pxqlyv0gtGn0nLcFcgro0wenreH0tte0NNmTqJAD+NWS26JOxZzgW
Mx0x3KVONZdohjnReFelU67MkPr+9AI=
=gzTD
-----END PGP SIGNATURE-----
SIGNATURE

export VDM_PACKAGES_URL=https://registry.invalid
export VDM_PACKAGES_USER=test-publisher VDM_PACKAGES_TOKEN=test-only
export GITHUB_STEP_SUMMARY="$work/summary"
export PATH="$work/bin:$PATH"
asset=joomengine-1.0.0-1-x86_64.pkg.tar.zst
printf 'native package fixture\n' > "$asset"
cat > bin/curl <<'CURL'
#!/usr/bin/env bash
set -euo pipefail
registry="$VDM_PACKAGES_URL/api/packages/joomengine/arch"
url=${!#}
user='' upload='' output='' status=''
while (($# > 1)); do
    case $1 in
        --user) user=$2; shift ;;
        --upload-file) upload=$2; shift ;;
        --output) output=$2; shift ;;
        --write-out) status=$2; shift ;;
    esac
    shift
done
code=200
if [[ -n $upload ]]; then
    [[ $url == "$registry/stable" && $user == 'test-publisher:test-only' ]]
    echo PUT >> registry/requests
    cp "$upload" registry/package
    # A concurrent writer can win the race after our initial anonymous 404.
    code=409
else
    [[ -z $user ]]
    case $url in
        "$registry/repository.key") cp registry/repository.key "$output" ;;
        "$registry/stable/x86_64/joomengine-1.0.0-1-x86_64.pkg.tar.zst.sig") cp registry/package.sig "$output" ;;
        "$registry/stable/x86_64/joomengine-1.0.0-1-x86_64.pkg.tar.zst")
            if [[ -f registry/package ]]; then cp registry/package "$output"; else code=404; fi ;;
        *) echo "Unexpected URL: $url" >&2; exit 1 ;;
    esac
fi
if [[ -n $status ]]; then printf '%s' "$code"; fi
CURL
chmod +x bin/curl

publish() {
    bash "$publisher" "$asset" arch/stable "arch/stable/x86_64/$asset" arch/repository.key "$fingerprint" verified
}
expect_failure() {
    if publish > log 2>&1; then
        echo "Publisher accepted $1" >&2
        exit 1
    fi
    test ! -e "verified/$asset"
}

fingerprint=0000000000000000000000000000000000000000 expect_failure 'an unexpected registry signing key'
test ! -e registry/requests
publish
cmp "$asset" "verified/$asset"
grep -Fq "$(sha256sum "$asset" | cut -d' ' -f1)" "$GITHUB_STEP_SUMMARY"
rm "verified/$asset"
publish
cmp "$asset" "verified/$asset"
rm "verified/$asset"

printf 'conflicting bytes\n' > registry/package
expect_failure 'a different package at the same version'
cp "$asset" registry/package
printf 'invalid signature\n' > registry/package.sig
expect_failure 'a package with an invalid Arch signature'
test "$(cat registry/requests)" = PUT
echo 'VDM publication, retry, conflict and signature checks passed.'
