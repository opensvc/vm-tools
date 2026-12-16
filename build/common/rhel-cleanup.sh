#!/bin/sh

echo "--- Begin rhel-cleanup.sh ---"

echo "reduce the grub menu time to 1 second"
sed -i -e 's/^GRUB_TIMEOUT=[0-9]\+$/GRUB_TIMEOUT=1/' /etc/default/grub
grub2-mkconfig -o /boot/grub2/grub.cfg

# The compilers, kernel-devel and headers stay: the nodes rebuild the zfs
# and drbd modules. rpm -e refuses to remove a package others depend on,
# where yum or dnf would remove these too.
if command -v dnf >/dev/null 2>&1
then
	PKGUTIL=dnf
else
	PKGUTIL=yum
fi

echo "Remove the previous kernels, keep the default one"
KEEP=$(grubby --default-kernel | sed -e 's#^/boot/vmlinuz-##')
if [ -n "$KEEP" ] && [ -d /lib/modules/$KEEP ]
then
	OLD=$(rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE}.%{ARCH}\n' \
		kernel kernel-core kernel-modules kernel-modules-core kernel-modules-extra kernel-devel \
		| awk -v keep="$KEEP" '$2 != keep {print $1 "-" $2}')
	if [ -n "$OLD" ]
	then
		echo "$OLD"
		rpm -e $OLD || echo "WARNING: failed to remove the previous kernels"
	fi
else
	echo "WARNING: no default kernel found, keep all the kernels"
fi

echo "Remove the rescue kernel and initramfs"
rpm -q dracut-config-rescue >/dev/null 2>&1 && { rpm -e dracut-config-rescue || echo "WARNING: failed to remove dracut-config-rescue"; }
if [ -d /boot/loader/entries ]
then
	# grub reads the boot entries from there (bls), no grub.cfg to rebuild
	rm -f /boot/vmlinuz-0-rescue-* /boot/initramfs-0-rescue-*
	rm -f /boot/loader/entries/*-0-rescue.conf
fi

echo "Remove java"
JAVA=$(rpm -qa 'java-*-openjdk*' 'jna')
[ -n "$JAVA" ] && { rpm -e $JAVA || echo "WARNING: failed to remove java"; }

# kernel-core requires linux-firmware: keep the package, without its files
echo "Delete the firmware files, and do not install them anymore"
echo '%_netsharedpath /usr/lib/firmware' >/etc/rpm/macros.netshared
rm -rf /usr/lib/firmware/*

echo "Remove the docker image archives, loaded by custom.sh"
rm -rf /opt/archives

echo "Clean all package cache information"
$PKGUTIL -y clean all
rm -rf /var/cache/dnf/* /var/cache/yum/*

rm -f /etc/udev/rules.d/70-persistent-net.rules;
rm -f /lib/udev/rules.d/75-persistent-net-generator.rules;
rm -rf /dev/.udev/;

if test -f /etc/sysconfig/network-scripts/ifcfg-*; then
    for ndev in /etc/sysconfig/network-scripts/ifcfg-*; do
        if [ "$(basename "$ndev")" != "ifcfg-lo" ]; then
            sed -i '/^HWADDR/d' "$ndev";
            sed -i '/^UUID/d' "$ndev";
        fi
    done
fi

echo "truncate any logs that have built up during the install"
find /var/log -type f -exec truncate --size=0 {} \;

echo "remove the install log"
rm -f /root/anaconda-ks.cfg /root/original-ks.cfg

echo "remove the contents of /tmp and /var/tmp"
rm -rf /tmp/* /var/tmp/*

echo "Force a new random seed to be generated"
rm -f /var/lib/systemd/random-seed

echo "Wipe netplan machine-id (DUID) so machines get unique ID generated on boot"
truncate -s 0 /etc/machine-id
if test -f /var/lib/dbus/machine-id
then
  truncate -s 0 /var/lib/dbus/machine-id 
fi

echo "Clear the history so our install commands aren't there"
rm -f /root/.wget-hsts
export HISTSIZE=0

echo "Locking user: packer"
sudo passwd -l packer

# The build disk is attached with discard=unmap: fstrim gives the freed
# space back to the qcow2, the compaction then skips it. The zero fill is
# the fallback, for the kernels without discard on virtio-blk (< 5.0).
# The rhel7 fstrim -a silently skips the filesystems without discard, and
# exits 0: check it trimmed something.
sync
if ! fstrim -av | tee /dev/stderr | grep -q trimmed
then
	echo "WARNING: fstrim trimmed nothing, fall back to the zero fill"
	for mnt in $(findmnt -n -l -t xfs,ext4 -o TARGET)
	do
		dd if=/dev/zero of=$mnt/EMPTY bs=1M status=none || /bin/true
		sync
		rm -f $mnt/EMPTY
	done
fi

sync; sync

echo "--- End cleanup.sh ---"

exit 0
