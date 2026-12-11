#!/bin/bash -eux

echo "--- Begin Suse cleanup.sh ---"

echo "cloud-init"
cloud-init clean

echo "Cleanup old kernels (avoid dracut err 107 complaining against missing zfs.ko for all kernel versions except this one)"
CURRENT_VER=$(uname -r| sed -e 's/-default//')
rpm -qa | grep -E "kernel-default|kernel-source" | grep -v ${CURRENT_VER} | xargs sudo zypper --non-interactive remove

echo "delete the massive firmware files"
rm -rf /lib/firmware/*
rm -rf /usr/share/doc/linux-firmware/*

echo "remove /usr/share/doc/"
rm -rf /usr/share/doc/*

echo "remove /var/cache, except the lxc caches the qa tests use"
find /var/cache -path /var/cache/lxc -prune -o -type f -exec rm -f {} +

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

echo "remove the contents of /opt/archives"
rm -rf /opt/archives

echo "force a new random seed to be generated"
rm -f /var/lib/systemd/random-seed

echo "clear the history so our install isn't there"
rm -f /root/.wget-hsts
export HISTSIZE=0

echo "removing udev persistent naming rules"
rm -f /etc/udev/rules.d/*

echo "removing network configurations"
for file in ifcfg-br0 ifcfg-eth0
do
	if test -f /etc/sysconfig/network/$file
	then
		rm -f /etc/sysconfig/network/$file
	fi
done

echo "removing NetworkManager configurations"
test -d /etc/NetworkManager/system-connections && rm -f /etc/NetworkManager/system-connections/*

echo "Remove ssh host keys"
rm -f /etc/ssh/ssh_host_*

# With CLEANUP_TRIM=yes, the build disk is attached with discard=unmap:
# fstrim gives the free space back to the qcow2, which the compaction then
# skips, without the zero fill and the btrfs chunks it allocates. The zero
# fill stays the fallback, and the only way for the builds without discard.
ZERO_FILL=yes
if [ "${CLEANUP_TRIM:-}" = "yes" ]
then
	if fstrim -av
	then
		ZERO_FILL=no
	else
		echo "WARNING: fstrim failed, fall back to the zero fill"
	fi
fi

if [ "$ZERO_FILL" = "yes" ]
then
	dd if=/dev/zero of=/EMPTY bs=1M || /bin/true
	rm -f /EMPTY
fi

# On btrfs, the zero fill above turns every free byte into data chunks, which
# stay allocated once /EMPTY is removed: the image shipped with its root fully
# allocated, and the first boot of a VM could fail to remove an empty chunk,
# "BTRFS: Transaction aborted (error -28)" in btrfs_remove_chunk, its root
# then read-only, cloud-init, sshd and docker failing. Give the chunks the
# zero fill emptied back to the unallocated space.
if [ "$ZERO_FILL" = "yes" ] && [ "$(findmnt -n -o FSTYPE /)" = "btrfs" ]
then
	echo "btrfs: release the chunks the zero fill allocated"
	btrfs filesystem usage -h / | sed -n '1,4p'
	btrfs balance start -dusage=50 -musage=50 / || /bin/true
	btrfs filesystem usage -h / | sed -n '1,4p'
fi

#echo "Locking user: packer"
#sudo passwd -l packer

sync; sync

echo "--- End cleanup.sh ---"
