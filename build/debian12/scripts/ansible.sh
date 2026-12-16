#!/bin/bash -eu

echo "--- Begin ansible.sh ---"

export DEBIAN_FRONTEND=noninteractive

apt -y install software-properties-common

# see https://docs.ansible.com/ansible/latest/installation_guide/installation_distros.html#installing-ansible-on-debian

UBUNTU_CODENAME=jammy
wget -O- "https://keyserver.ubuntu.com/pks/lookup?fingerprint=on&op=get&search=0x6125E2A8C77F2818FB7BD15B93C4A3FD7BB9C367" | sudo gpg --dearmour -o /usr/share/keyrings/ansible-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/ansible-archive-keyring.gpg] http://ppa.launchpad.net/ansible/ansible/ubuntu $UBUNTU_CODENAME main" | sudo tee /etc/apt/sources.list.d/ansible.list
# the script runs with "bash script", the shebang -eu does not apply:
# fail explicitly, an index failing to download must stop the build here
sudo apt-get update --error-on=any || { echo "ERROR: apt-get update failed"; exit 1; }
sudo apt-get -y install ansible || { echo "ERROR: ansible install failed"; exit 1; }
command -v ansible-galaxy >/dev/null || { echo "ERROR: ansible-galaxy not found"; exit 1; }

apt clean

echo "--- End ansible.sh ---"
