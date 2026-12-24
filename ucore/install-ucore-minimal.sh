#!/usr/bin/env bash

set -ouex pipefail

ARCH="$(rpm -E %{_arch})"
RELEASE="$(rpm -E %fedora)"

case "${KERNEL_FLAVOR}" in
"longterm"*)
  KERNEL_NAME="kernel-longterm"
  ;;
*)
  KERNEL_NAME="kernel"
  ;;
esac

pushd /tmp/rpms/kernel
KERNEL_VERSION=$(find "$KERNEL_NAME"-*.rpm | grep -P "$KERNEL_NAME-(\d+\.\d+\.\d+)-.*\.fc${RELEASE}\.${ARCH}" | sed -E "s/$KERNEL_NAME-//" | sed -E 's/\.rpm//')
popd

#### PREPARE
# Fedora's mirror list and repository metadata can briefly disagree.
if ! dnf makecache; then
    sleep 60
    dnf makecache
fi

dnf -y install dnf5-plugins

# F45 stores vendor repos under /usr/share/dnf5/repos.d. Discover IDs through
# DNF and write overrides instead of editing files in either repo directory.
REPO_IDS="$(dnf5 repo list --all --json | jq -er 'map(.id) | join("\n")')"
for REPO in updates-testing fedora-cisco-openh264 fedora-cisco-openh264-debuginfo fedora-cisco-openh264-source; do
    if [[ "${REPO}" == updates-testing && "${UCORE_STREAM}" != testing ]]; then
        continue
    fi
    if ! grep -Fxq -- "${REPO}" <<< "${REPO_IDS}"; then
        echo "Skipping absent optional repository: ${REPO}"
        continue
    fi
    if [[ "${REPO}" == updates-testing ]]; then
        dnf5 config-manager setopt "${REPO}.enabled=1"
    else
        dnf5 config-manager setopt "${REPO}.enabled=0"
    fi
done

# keep ublue-os COPR repos scoped to the packages that explicitly need them
dnf -y copr enable ublue-os/packages && dnf -y copr disable ublue-os/packages
dnf -y copr enable ublue-os/staging && dnf -y copr disable ublue-os/staging

#### INSTALL
/ctx/fix-coreos-selinux-policy.sh

# inspect to see what RPMS we copied in
find /tmp/rpms/

# provide ublue-akmods public_key for MOK enroll
dnf -y install /tmp/rpms/akmods-zfs/ucore/ublue-os-ucore-addons*.rpm

dnf -y --enable-repo='copr:copr.fedorainfracloud.org:ublue-os:packages' install ublue-os-signing

# bootc images must not contain both /etc and /usr/etc. Remove the signing
# package's defaults before later package installs can add persistent state.
rm -rf /usr/etc

# mitigate problem on F43 where during kernel install, dracut errors and fails
# create a shim to bypass all of kernel-install... maybe not safe?
#mv /usr/sbin/kernel-install /usr/sbin/kernel-install.bak
#printf '%s\n' '#!/bin/sh' 'exit 0' > /usr/sbin/kernel-install
#mv -f /usr/sbin/kernel-install.bak /usr/sbin/kernel-install
#
# create a shim to bypass kernel install triggering dracut/rpm-ostree
# seems to be minimal impact, but allows progress on build
# NOTE: these shims are left in place permanently to support downstream
# builds, original files kept for reference
cd /usr/lib/kernel/install.d \
&& mv 05-rpmostree.install 05-rpmostree.install.original \
&& mv 50-dracut.install 50-dracut.install.original \
&& printf '%s\n' '#!/bin/sh' 'exit 0' > 05-rpmostree.install \
&& printf '%s\n' '#!/bin/sh' 'exit 0' > 50-dracut.install \
&& chmod +x  05-rpmostree.install 50-dracut.install
# instead of shims, could skip scriptlets: dnf install -y --setopt=tsflags=noscripts
# but skipping all scriptlets for kernel install may not be safe

# Replace Existing Kernel with packages from akmods cached kernel
for pkg in kernel kernel-core kernel-modules kernel-modules-core kernel-modules-extra; do
    if rpm -q $pkg >/dev/null 2>&1; then
        rpm --erase $pkg --nodeps
    fi
done

# Ensure /usr/lib/modules is empty before installing new kernel
rm -rf /usr/lib/modules/*

echo "Install $KERNEL_NAME version ${KERNEL_VERSION} from kernel-cache."
dnf -y install \
    /tmp/rpms/kernel/"$KERNEL_NAME"-[0-9]*.rpm \
    /tmp/rpms/kernel/"$KERNEL_NAME"-core-*.rpm \
    /tmp/rpms/kernel/"$KERNEL_NAME"-modules-*.rpm

# Ensure kernel packages can't be updated by other dnf operations
dnf versionlock add "$KERNEL_NAME" "$KERNEL_NAME"-core "$KERNEL_NAME"-modules "$KERNEL_NAME"-modules-core "$KERNEL_NAME"-modules-extra

# Reinstalling the kernel restores devicetrees FCOS removes to fit /boot; remove them again
# https://github.com/coreos/fedora-coreos-tracker/issues/2004
# https://github.com/coreos/fedora-coreos-tracker/issues/2222
if [[ "aarch64" == "${ARCH}" ]]; then
    if [[ "${RELEASE}" -ge 45 ]]; then
        rm -rf /usr/lib/modules/*aarch64/dtb/*
    else
        rm -rf /usr/lib/modules/*aarch64/dtb/qcom/
    fi
fi

# Regenerate initramfs, for new kernel; not including NVIDIA or ZFS kmods
QUALIFIED_KERNEL="$(rpm -qa | grep -P "$KERNEL_NAME-(\d+\.\d+\.\d+)" | sed -E "s/$KERNEL_NAME-//")"
/usr/bin/dracut --no-hostonly --kver "$QUALIFIED_KERNEL" --reproducible -v --add ostree -f "/lib/modules/$QUALIFIED_KERNEL/initramfs.img"
chmod 0600 "/lib/modules/$QUALIFIED_KERNEL/initramfs.img"

## ALWAYS: install ZFS (and sanoid deps)
# uCore does not support ZFS as rootfs, thus does not provide it in the initramfs
dnf -y install /tmp/rpms/akmods-zfs/kmods/zfs/*.rpm /tmp/rpms/akmods-zfs/kmods/zfs/other/zfs-dracut-*.rpm
# for some reason depmod ran automatically with zfs 2.1 but not with 2.2
echo "Update modules.dep, etc..."
depmod -a "${KERNEL_VERSION}"

## CONDITIONAL: install packages specific to x86_64
if [[ "x86_64" == "${ARCH}" ]]; then
    dnf -y install intel-compute-runtime
fi

## ALWAYS: install regular packages
dnf -y --enable-repo=tailscale-stable install tailscale

# install packages
# Keep python3-six until setroubleshoot-plugins declares the dependency or
# stops importing six in catchall_boolean.py (uCore #506).
dnf -y install \
    bootc \
    cockpit-files \
    cockpit-networkmanager \
    cockpit-podman \
    cockpit-selinux \
    cockpit-system \
    docker-buildx \
    docker-compose \
    firewalld \
    fwupd-efi \
    open-vm-tools \
    podman \
    podman-compose \
    pv \
    python3-six \
    qemu-guest-agent \
    tmux \
    wireguard-tools

# Podman 6.2.0 breaks rootless CDI with custom user namespaces.
# Remove once FCOS stable ships a fixed version.
# https://github.com/podman-container-tools/podman/issues/30233
if [[ "$(rpm -q --qf '%{VERSION}' podman)" == "6.2.0" ]]; then
    dnf -y upgrade podman
    if [[ "$(rpm -q --qf '%{VERSION}' podman)" == "6.2.0" ]]; then
        echo "Podman 6.2.0 is still installed after upgrade; see podman#30233" >&2
        exit 1
    fi
fi

# install tuned without weak deps (skip kernel-tools and python3-perf)
dnf -y install --setopt=install_weak_deps=False \
    tuned \
    tuned-profiles-atomic

# tweak os-release
sed -i '/^PRETTY_NAME/s/"$/ (uCore minimal)"/' /usr/lib/os-release
sed -i 's|^VARIANT_ID=.*|VARIANT_ID=ucore|' /usr/lib/os-release
sed -i 's|^VARIANT=.*|VARIANT="uCore"|' /usr/lib/os-release
