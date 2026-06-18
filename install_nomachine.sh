#!/usr/bin/env bash
# Install the NoMachine SERVER on the Xavier (aarch64 / ARMv8).
# RUN ON THE XAVIER.  After this, connect from your PC's NoMachine client
# to this machine's IP on port 4000 (NX protocol) using your Linux login.
#
# NoMachine has no apt repo, so we download the .deb directly. If the version
# below 404s, grab the current ARMv8 DEB link from:
#   https://www.nomachine.com/download/download&id=115   (Linux ARMv8 DEB)
# and pass it as the first arg:  ./install_nomachine.sh <url>
set -e

URL="${1:-https://download.nomachine.com/download/8.16/Arm/nomachine_8.16.1_1_arm64.deb}"

ARCH="$(uname -m)"
if [ "$ARCH" != "aarch64" ]; then
    echo "WARNING: this machine is '$ARCH', not aarch64."
    echo "Make sure \$URL points at the package for your arch."
fi

TMP="$(mktemp -d)"
DEB="$TMP/nomachine.deb"

echo ">>> downloading: $URL"
wget -O "$DEB" "$URL"

echo ">>> installing"
sudo dpkg -i "$DEB" || sudo apt-get -f install -y

rm -rf "$TMP"

echo ">>> server status"
sudo /usr/NX/bin/nxserver --status || true

echo
echo "Done. Connect from your PC's NoMachine client to:"
ip -br addr show | awk '{print "   "$0}'
echo "   port 4000  (NX protocol)  -- log in as your Linux user (e.g. group4)"
