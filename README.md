# Proxmox VE SR-IOV Manager

This is a suite of scripts that makes management of SRIOV devices (currently only VFs for NICs are supported) easier on PVE nodes. It can optionally generate PCI mappings in the PVE configuration to allow more descriptive names to be used in VM configurations.

## Requirements

Reasonable recent version of Proxmox VE (9.2 was used during development), Bash, Python 3.9+, iproute2, and SR-IOV capabl NIC with IOMMU enabled for passthrough in the kernel. If used, the scripts uses `pvesh` to add the PCI mappings to PVE.

As always, when working with VFs, avoid changing VFs on running VMs as it may reset the PF or VF and cause short outages.

## Installation

There are two main components involved:
* srvio-vfs-init / sriov-vfs-save - Initializes the VFs and sets MAC addresses, VLANs, etc. - sriov-vfs-save takes the current VF configuration, including MAC addresses, VLANs, spoof-check, and trust settings and saves it to /etc/sriov-vfs.conf
* srvio-vfs-map (optional) - builds PCI mappings at the data center level. Scripts checks existing mapping configuration and only creates missing ones. There is built-in concurrency checks (in case of multiple nodes booting simultaneously) using the digest function of `pvesh`.

Both parts are intended be enabled as systemd service to run at boot (sriov-vfs-save isn't run during boot - that must be run manually when needed.)

Run `install.sh` from the archive directory. If no arguments are given, the script will guide you through the installation process. If doing an unattended installation, use `--with-mapping` or `--without-mapping` depending on the desired set up. `--enable` configures the services to start at boot.

You must create /etc/sriov-vfs.conf yourself as providing a sane default is hard given that every environment is unique. First step is to identify your PFs with `lspci -D` and use those PCI addresses in the configuration file.

As you edit the configuration file, remember these points:
* Ensure HOST_ID is unique on every node to avoid generating identical MAC addresses on several nodes.
* Each PF (and port) has its own line in PF_CONFIG: PCI address, port ID, and number of VFs to create (up to 256 sbuject to hardware limitations).
* By default, all VFs are initialized with the settings defined in the DEFAULT_* variables. You can override this on a per-VF basis with a line in VF_CONFIG: physical port, VF index, VLAN, spoof-check, trust, and optionally a locally administered unicast MAC.
* Default MAC address format is `02:25:HH:PP:VV:00`, where: HH = host ID, PP = physical port, VV = VF ID.

## Using the scripts

```sh
systemctl start sriov-vfs.service
sriov-vfs-save --dry-run
sriov-vfs-map --dry-run  # if installed
systemctl start sriov-vfs-map.service  # if installed
```

 If you manually change properties of a VF with something like `ip link`, you can use `sriov-vfs-save` to capture the changes. It prints a diff, creates a timestamped backup of /etc/sriov-vfs.conf and replaces the config file.

Generated PCI mapping names follow a `sriov-p<PORT>-vf<VF_IF>` scheme. You can set `PCI_MAPPING_PREFIX` to customize that. `sriov-vfs-map` creates missing PCI mapping resources; it only adds or modified local node entries - entries created by other nodes are untouched. If run with `--dry-run` you can verify whether changes are detected before making any changes. 

If hardware is removed or added, it is likely to change the PCI topology. In those cases, `--update` is required to authorize other local identity changes (PCI addresses for example). If only the IOMMU group is change, this does not require use of `--update` - these changes are automatically corrected after performing relevant checks. The script does not detect or delete stale mappings, you must delete these manually.

## Boot behaviour

The optional sriov-vfs-map systemd unit depends on VF initialisation and that `pve-cluster` is operational. It is inserted in the boot process, so that it runs after corosync and before pve-guests are started. Note: Corosync startup does not guarantee quorum has been established: the mapping script exits with exit code 2 when non-quorum is detected. Inspect output of `journalctl -b -u sriov-vfs.service -u sriov-vfs-map.service` if you experience issues - the scripts should provide hints as to what is going on.

## Tested envionment

Intel E810 and E835-based NICs were used during development. Other NICs/drivers may behave differently, so feel free to contribute changes for other NICs. The installer does not install dependencies, configure BIOS/IOMMU settings, change hardware settings, or remove existing installations of the script.

## Licence

MIT (see LICENSE).
