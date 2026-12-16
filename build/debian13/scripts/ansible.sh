#!/bin/bash -eu

echo "--- Begin ansible.sh ---"

export DEBIAN_FRONTEND=noninteractive

# the script runs with "bash script", the shebang -eu does not apply:
# fail explicitly, an index failing to download must stop the build here
sudo apt-get update --error-on=any || { echo "ERROR: apt-get update failed"; exit 1; }
sudo apt-get -y install ansible || { echo "ERROR: ansible install failed"; exit 1; }
command -v ansible-galaxy >/dev/null || { echo "ERROR: ansible-galaxy not found"; exit 1; }

apt clean

echo "--- End ansible.sh ---"
