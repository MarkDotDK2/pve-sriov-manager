#!/bin/bash
set -Eeuo pipefail

put() {
    local src=$1 dest=$2 mode=$3
    if [[ -e $dest || -L $dest ]]; then cp -a --parents "$dest" "$backup"; fi
    install -o root -g root -m "$mode" "$src" "$dest"
}

usage() {
    echo 'Usage: install.sh [--with-mapping|--without-mapping] [--enable]'
}

map=ask
enable=no

for arg in "$@"; do
    case "$arg" in
        --with-mapping) [[ $map != no ]] || { usage; exit 1; }; map=yes;;
        --without-mapping) [[ $map != yes ]] || { usage; exit 1; }; map=no;;
        --enable) enable=yes;;
        --help|-h) usage; exit 0;;
        *) usage; exit 1;;
    esac
done

[[ $EUID == 0 ]] || { echo 'Run as root!!' >&2; exit 1; }

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

if [[ $map == ask ]]; then
    [[ -t 0 ]] || { echo 'Specify --with-mapping or --without-mapping.' >&2; exit 1; }
    read -r -p 'Install optional Proxmox PCI mapping support? [y/N] ' answer
    case "$answer" in y|Y|yes|YES) map=yes;; *) map=no;; esac
fi

for cmd in python3 ip modprobe systemctl install; do 
    command -v "$cmd" >/dev/null || { echo "Can't find $cmd" >&2; exit 1; }
done

if [[ $map == yes ]]; then
    command -v pvesh >/dev/null || { echo "Can't find pvesh" >&2; exit 1; }
fi

config=/etc/sriov-vfs.conf

if [[ $enable == yes ]]; then
    [[ -f $config ]] || { echo 'Install and make initial configuration first, then rerun with --enable.' >&2; exit 1; }
    
    bash -n "$config"

    # trying to make things a bit safer to perform a few permission checks. Not sure how much it adds though.
    [[ $(stat -c %u "$config") == 0 && ! -L $config ]] || { echo 'Configuration must be a root-owned regular file.' >&2; exit 1; }
    [[ $(stat -c %a "$config") == 600 ]] || { echo 'Set configuration mode to 600 first.' >&2; exit 1; }
    ( PF_CONFIG=(); BIND_VFIO=yes; source "$config"; (( ${#PF_CONFIG[@]} > 0 )); [[ $map != yes || $BIND_VFIO == yes ]] ) || { echo 'Configure PF_CONFIG and, for mapping, BIND_VFIO=yes first.' >&2; exit 1; }
fi

backup=$(mktemp -d /var/backups/pve-sriov-manager.XXXXXXXX)
chmod 700 "$backup"

put scripts/sriov-vfs-init /usr/local/sbin/sriov-vfs-init 750
put scripts/sriov-vfs-save /usr/local/sbin/sriov-vfs-save 750
put systemd/sriov-vfs.service /etc/systemd/system/sriov-vfs.service 644

if [[ ! -e $config && ! -L $config ]]; then
    install -o root -g root -m 600 config/sriov-vfs.conf.example "$config"
else
    echo "Preserving existing $config"
fi

if [[ $map == yes ]]; then
    put scripts/sriov-vfs-map /usr/local/sbin/sriov-vfs-map 750
    put systemd/sriov-vfs-map.service /etc/systemd/system/sriov-vfs-map.service 644
else
    echo 'Skipping mapping installation.'
fi

systemctl daemon-reload

if [[ $enable == yes ]]; then
    systemctl enable sriov-vfs.service
    if [[ $map == yes ]]; then systemctl enable sriov-vfs-map.service; fi
fi

echo "Backups: $backup"
echo 'No services started and no hardware or PCI mappings changed.'
echo 'Review /etc/sriov-vfs.conf before enabling or starting services.'

if [[ $enable == no ]]; then
    echo 'Enable at next boot with install.sh --enable and the same mapping option, after configuring.'
fi
