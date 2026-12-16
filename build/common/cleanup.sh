#!/bin/bash

# credits to bento project

echo "--- Begin cleanup.sh ---"

echo "cloud-init"
cloud-init clean

echo "remove obsolete networking packages"
apt-get -y purge ppp pppconfig pppoeconf;

echo "remove packages we don't need"
# not usbutils: libosinfo depends on it on ubuntu 20.04, and its purge
# removes virtinst, which the kvm tests of the nodes need
apt-get -y purge popularity-contest command-not-found friendly-recovery laptop-detect motd-news-config grub-legacy-ec2

# 22.04+ don't have this
echo "remove the fonts-ubuntu-font-family-console"
apt-get -y purge fonts-ubuntu-font-family-console || true;

# 21.04+ don't have this
echo "remove the installation-report"
apt-get -y purge popularity-contest installation-report || true;

echo "remove the console font"
apt-get -y purge fonts-ubuntu-console || true;

echo "removing command-not-found-data"
# 19.10+ don't have this package so fail gracefully
apt-get -y purge command-not-found-data || true;

echo "removing debug package"
# only debian12 installs it, for the drbd build
if dpkg -s linux-image-$(uname -r)-dbg >/dev/null 2>&1
then
	apt -y purge linux-image-$(uname -r)-dbg || true
fi

echo "removing overloaded ansible ppa reference"
rm -f /etc/apt/sources.list.d/ansible* || true;

# Exclude the files we don't need w/o uninstalling linux-firmware
echo "Setup dpkg excludes for linux-firmware"
cat <<_EOF_ | cat >> /etc/dpkg/dpkg.cfg.d/excludes
#BENTO-BEGIN
path-exclude=/lib/firmware/*
path-exclude=/usr/share/doc/linux-firmware/*
#BENTO-END
_EOF_

echo "delete the massive firmware files"
rm -rf /lib/firmware/*
rm -rf /usr/share/doc/linux-firmware/*

# the qa tests only use lxc
if dpkg -s snapd >/dev/null 2>&1
then
	echo "remove the snaps and snapd"
	for snap in $(snap list 2>/dev/null | awk 'NR>1 && $1!="snapd" && $1 !~ /^core/ {print $1}') \
		    $(snap list 2>/dev/null | awk 'NR>1 && $1 ~ /^core/ {print $1}') snapd
	do
		timeout 300 snap remove --purge $snap || true
	done
	for pkg in snapd lxd-agent-loader lxd-installer
	do
		dpkg -s $pkg >/dev/null 2>&1 && apt-get -y purge $pkg
	done
	rm -rf /snap /var/snap /var/lib/snapd /var/cache/snapd /root/snap
	cat <<_EOF_ >/etc/apt/preferences.d/no-snapd
Package: snapd
Pin: release *
Pin-Priority: -10
_EOF_
fi

# autoremove keeps the previous kernel (running during the build, or kept
# for rollback). Keep only the kernel the meta package points to: the one
# grub boots, and the one the drbd and zfs modules are built for.
KEEP=$(dpkg-query -W -f='${Depends}\n' linux-image-generic linux-image-amd64 2>/dev/null | grep -o 'linux-image-[0-9][^ ,]*' | head -1 | sed 's/^linux-image-//')
if [ -n "$KEEP" ] && [ -d /lib/modules/$KEEP ]
then
	# the previous kernel may be the running one: do not abort its removal
	echo "linux-base linux-base/removing-running-kernel boolean false" | debconf-set-selections
	installed() { dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' "$@" 2>/dev/null | awk '$1=="ii" {print $2}'; }
	for ver in $(installed 'linux-image-[0-9]*' | grep -v -- '-dbg$' | sed 's/^linux-image-//')
	do
		[ "$ver" = "$KEEP" ] && continue
		base=${ver%-generic}
		base=${base%-amd64}
		pkgs=$(installed linux-image-$ver linux-modules-$ver linux-modules-extra-$ver \
			linux-headers-$ver linux-headers-$base linux-headers-$base-common)
		echo "remove the previous kernel $ver: $pkgs"
		DEBIAN_FRONTEND=noninteractive apt-get -y purge $pkgs || echo "WARNING: failed to remove the kernel $ver"
	done
	# the dkms modules of the removed kernels are left behind
	for dir in /lib/modules/*
	do
		ver=${dir#/lib/modules/}
		[ "$ver" = "$KEEP" ] && continue
		[ -e /boot/vmlinuz-$ver ] && continue
		echo "remove $dir, no kernel left for it"
		rm -rf $dir
	done
else
	echo "WARNING: no kernel meta package found, keep all the kernels"
fi

echo "autoremoving packages and cleaning apt data"
apt-get -y autoremove;
apt-get -y clean;
rm -rf /var/lib/apt/lists/*

echo "remove /usr/share/doc/"
rm -rf /usr/share/doc/*

rm -rf /opt/archives

#echo "remove /var/cache"
#find /var/cache -type f -exec rm -rf {} \;

echo "truncate any logs that have built up during the install"
find /var/log -type f -exec truncate --size=0 {} \;

echo "blank netplan machine-id (DUID) so machines get unique ID generated on boot"
truncate -s 0 /etc/machine-id
if test -f /var/lib/dbus/machine-id
then
  truncate -s 0 /var/lib/dbus/machine-id  # if not symlinked to "/etc/machine-id"
fi

echo "remove the contents of /tmp and /var/tmp"
rm -rf /tmp/* /var/tmp/*

# the ubuntu installer sizes /swap.img from the build vm memory (~4G),
# recreate it smaller, and check it is usable before going on
SWAPFILE=/swap.img
SWAPSIZE_MB=1024
if [ -f $SWAPFILE ] && grep -qE "^$SWAPFILE[[:space:]]+none[[:space:]]+swap" /etc/fstab
then
	echo "recreate $SWAPFILE with ${SWAPSIZE_MB}M"
	swapoff $SWAPFILE 2>/dev/null
	rm -f $SWAPFILE
	dd if=/dev/zero of=$SWAPFILE bs=1M count=$SWAPSIZE_MB status=none || exit 1
	chmod 600 $SWAPFILE
	mkswap $SWAPFILE || exit 1
	swapon $SWAPFILE || exit 1
	swapon --show
fi

echo "force a new random seed to be generated"
rm -f /var/lib/systemd/random-seed

echo "clear the history so our install isn't there"
rm -f /root/.wget-hsts
export HISTSIZE=0

dd if=/dev/zero of=/EMPTY bs=1M || /bin/true
rm -f /EMPTY

echo "Locking user: packer"
sudo passwd -l packer

sync; sync

echo "--- End cleanup.sh ---"

exit 0
