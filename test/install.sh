#!/bin/sh
# Test the normal download path without a network, tag push or Ship compiler.
set -eu
assets=$(CDPATH="" cd -- "${1:-dist}" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
unset SHIP_SDK SHIP_C TELESHIP_ASSET_DIR TELESCOPE_TARGET
export TELESHIP_REPO=test/fixture
mkdir "$tmp/bin" "$tmp/assets" "$tmp/plugin"
cp "$assets"/SHA256SUMS "$assets"/ship_native_files-*.so "$tmp/assets/"
cp -R build.sh src data doc plugin LICENSE tools "$tmp/plugin/"
cd "$tmp/plugin"
git init -q
git add .
git -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm fixture
git -c tag.gpgsign=false tag v1.0.0
cat > "$tmp/bin/curl" <<'MOCK'
#!/bin/sh
set -eu
name=${4##*/}
test "$4" = "https://github.com/test/fixture/releases/download/v1.0.0/$name"
cp "$FIXTURE/assets/$name" "$3"
MOCK
chmod +x "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH" FIXTURE="$tmp"
sh build.sh .
cmp lua/ship_native_files.so "$tmp/assets/ship_native_files-x86_64-linux-gnu.so"
cp lua/ship_native_files.so "$tmp/good"
reject() {
  if sh build.sh . > "$tmp/error" 2>&1; then echo "unexpected install success" >&2; exit 1; fi
  grep -F "$1" "$tmp/error"
  cmp "$tmp/good" lua/ship_native_files.so
}
printf 'corrupt' >> "$tmp/assets/ship_native_files-x86_64-linux-gnu.so"
reject "SHA-256 mismatch"
cp "$tmp/assets/ship_native_files-aarch64-linux-gnu.so" "$tmp/assets/ship_native_files-x86_64-linux-gnu.so"
(cd "$tmp/assets" && sha256sum ship_native_files-*.so > SHA256SUMS)
reject "not a shared object for x86_64-linux-gnu"
: > "$tmp/assets/SHA256SUMS"
reject "Missing or invalid SHA-256"
echo '; changed' >> src/files-native.sexp
reject "no release build matches"
echo "PASS: tagged install, checksum and CPU checks, stale sources and preservation of existing runtime"
