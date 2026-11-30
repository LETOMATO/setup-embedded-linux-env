#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_VERSION="2.1.0"
BACKUP_ROOT=/var/backups/embed-env
STATE_DIR=/var/lib/embed-env
LOG_DIR=/var/log/embed-env
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
BACKUP_DIR="$BACKUP_ROOT/$TIMESTAMP"
LOG_FILE="$LOG_DIR/setup-$TIMESTAMP.log"
STATE_FILE="$STATE_DIR/setup.state"
ARCH_SET=all TOOLCHAIN_SOURCE=apt WITH_QEMU=1 WITH_YOCTO_DEPS=1 WITH_UBOOT_TOOLS=1 WITH_ROS=no
DRY_RUN=0 FORCE=0 ACTION=install
MIRROR_MODE=auto MIRROR_ACTIVE=0 ORIGINAL_APT_SOURCES=0
OS_ID= OS_VER= OS_CODENAME= HOST_ARCH=
C_RESET=$'\033[0m' C_GREEN=$'\033[0;32m' C_YELLOW=$'\033[0;33m' C_RED=$'\033[0;31m'
log() {
	local lv=$1
	shift
	printf '[%s] [%s] %s\n' "$(date '+%F %T')" "$lv" "$*" | tee -a "$LOG_FILE"
}
info() { log INFO "$@"; }
ok() { printf '%s[OK]%s %s\n' "$C_GREEN" "$C_RESET" "$*" | tee -a "$LOG_FILE"; }
warn() { printf '%s[WARN]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" | tee -a "$LOG_FILE"; }
die() {
	printf '%s[ERROR]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2
	exit 1
}
need_root() { ((EUID == 0)) || die 'Please run with sudo'; }
usage() {
	cat <<'USAGE'
Usage: sudo ./setup-embedded-linux-env.sh [options]
  --arch all|native|arm|arm64|riscv|arm,arm64,riscv
  --toolchain-source apt|arm-official
  --with-ros no|auto|foxy|humble|jazzy|noetic
  --with-qemu | --no-qemu
  --with-yocto-deps | --no-yocto-deps
  --with-uboot-tools | --no-uboot-tools
  --mirror auto|never  Test foreign access and temporarily use a China mirror if needed (default: auto)
  --dry-run       Show planned actions without writing files or installing packages
  --force         Ignore completed-step markers
  --status        Show system and tool status
  --restore       Restore APT configuration from the latest backup
USAGE
}
parse_args() {
	while (($#)); do
		case $1 in
		--arch | --toolchain-source | --with-ros | --mirror)
			(($# >= 2)) || die "$1 requires a value"
			case $1 in --arch) ARCH_SET=$2 ;; --toolchain-source) TOOLCHAIN_SOURCE=$2 ;; --with-ros) WITH_ROS=$2 ;; --mirror) MIRROR_MODE=$2 ;; esac
			shift 2
			;;
		--with-qemu)
			WITH_QEMU=1
			shift
			;;
		--no-qemu)
			WITH_QEMU=0
			shift
			;;
		--with-yocto-deps)
			WITH_YOCTO_DEPS=1
			shift
			;;
		--no-yocto-deps)
			WITH_YOCTO_DEPS=0
			shift
			;;
		--with-uboot-tools)
			WITH_UBOOT_TOOLS=1
			shift
			;;
		--no-uboot-tools)
			WITH_UBOOT_TOOLS=0
			shift
			;;
		--dry-run)
			DRY_RUN=1
			shift
			;;
		--force)
			FORCE=1
			shift
			;;
		--status)
			ACTION=status
			shift
			;;
		--restore)
			ACTION=restore
			shift
			;;
		-h | --help)
			usage
			exit 0
			;;
		*) die "Unknown option: $1" ;;
		esac
	done
	case "$ARCH_SET" in all | native | x86 | x86_64 | arm | arm64 | riscv) ;; *) [[ "$ARCH_SET" =~ ^(arm|arm64|riscv)(,(arm|arm64|riscv))*$ ]] || die "Invalid --arch value: $ARCH_SET" ;;
	esac
	[[ $TOOLCHAIN_SOURCE == apt || $TOOLCHAIN_SOURCE == arm-official ]] || die '--toolchain-source must be apt or arm-official'
	[[ $MIRROR_MODE == auto || $MIRROR_MODE == never ]] || die '--mirror must be auto or never'
	[[ $WITH_ROS == no || $WITH_ROS == auto || $WITH_ROS == foxy || $WITH_ROS == humble || $WITH_ROS == jazzy || $WITH_ROS == noetic ]] || die "Invalid ROS distribution: $WITH_ROS"
}
detect_os() {
	[[ -r /etc/os-release ]] || die 'Cannot read /etc/os-release'
	. /etc/os-release
	OS_ID=${ID:-unknown}
	OS_VER=${VERSION_ID:-unknown}
	OS_CODENAME=${VERSION_CODENAME:-unknown}
	HOST_ARCH=$(dpkg --print-architecture)
	[[ $OS_ID == ubuntu ]] || die "Ubuntu is required; detected system: ${PRETTY_NAME:-$OS_ID}"
	case "$OS_CODENAME" in focal | jammy | noble) ;; *) die "Unsupported Ubuntu release $OS_VER ($OS_CODENAME); supported: 20.04/focal, 22.04/jammy, 24.04/noble" ;; esac
	info "Detected system: ${PRETTY_NAME:-Ubuntu $OS_VER} codename=$OS_CODENAME arch=$HOST_ARCH"
}
want_arch() { [[ $ARCH_SET == all || ",$ARCH_SET," == *",$1,"* ]]; }
is_native() { [[ $ARCH_SET == native || $ARCH_SET == x86 || $ARCH_SET == x86_64 ]]; }
ros_for_os() { case $OS_CODENAME in focal) echo foxy ;; jammy) echo humble ;; noble) echo jazzy ;; esac }
has_pkg() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }
run() {
	local desc=$1
	shift
	if ((DRY_RUN)); then
		info "[dry-run] $desc :: $*"
		return 0
	fi
	info "$desc"
	"$@"
}
apt_install() {
	local -a missing=()
	local p
	for p in "$@"; do has_pkg "$p" || missing+=("$p"); done
	((${#missing[@]})) || {
		ok 'All requested packages are already installed'
		return
	}
	run "Installing: ${missing[*]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"
}
mark_done() { ((DRY_RUN)) || {
	mkdir -p "$STATE_DIR"
	printf '%s=done %s\n' "$1" "$(date -Iseconds)" >>"$STATE_FILE"
}; }
is_done() { ((FORCE == 0)) && [[ -f $STATE_FILE ]] && grep -q "^$1=done" "$STATE_FILE"; }
backup() {
	((DRY_RUN)) && return
	mkdir -p "$BACKUP_DIR/apt" "$BACKUP_ROOT"
	[[ ! -e /etc/apt/sources.list ]] || cp -a /etc/apt/sources.list "$BACKUP_DIR/apt/"
	[[ ! -d /etc/apt/sources.list.d ]] || cp -a /etc/apt/sources.list.d "$BACKUP_DIR/apt/"
	printf '%s\n' "$TIMESTAMP" >"$BACKUP_ROOT/latest"
	ok "APT configuration backed up: $BACKUP_DIR"
}
restore() {
	need_root
	local stamp
	stamp=$(cat "$BACKUP_ROOT/latest" 2>/dev/null || true)
	[[ -n $stamp && -d $BACKUP_ROOT/$stamp/apt ]] || die 'No valid backup found'
	local b=$BACKUP_ROOT/$stamp/apt
	[[ ! -e $b/sources.list ]] || cp -a "$b/sources.list" /etc/apt/sources.list
	if [[ -d $b/sources.list.d ]]; then cp -a "$b/sources.list.d/." /etc/apt/sources.list.d/; fi
	apt-get update
	ok 'Restored APT files from backup (same-named files were overwritten)'
}
status() {
	printf 'System: %s %s (%s), architecture: %s\n' "$OS_ID" "$OS_VER" "$OS_CODENAME" "$HOST_ARCH"
	for c in gcc make cmake git arm-linux-gnueabihf-gcc aarch64-linux-gnu-gcc riscv64-linux-gnu-gcc qemu-system-aarch64 dtc minicom; do command -v "$c" >/dev/null && printf '[installed] %s\n' "$c" || printf '[missing] %s\n' "$c"; done
}
check_network_and_mirror() {
	[[ $MIRROR_MODE == auto ]] || {
		info 'Mirror fallback disabled'
		return
	}
	local foreign_ok=0 url
	for url in https://archive.ubuntu.com/ubuntu/ https://raw.githubusercontent.com/; do
		if curl -ILfsS --connect-timeout 5 --max-time 10 "$url" >/dev/null 2>&1; then
			foreign_ok=1
			break
		fi
	done
	if ((foreign_ok)); then
		ok 'Foreign download sources are reachable'
		return
	fi
	warn 'Foreign sources are unreachable; temporarily switching Ubuntu APT entries to the Tsinghua mirror'
	if ((DRY_RUN)); then
		info '[dry-run] Would back up APT sources and apply the temporary mirror'
		return
	fi
	local rel="$OS_CODENAME" mirror=""
	local candidate
	for candidate in https://mirrors.aliyun.com/ubuntu https://mirrors.cloud.aliyuncs.com/ubuntu http://mirrors.tuna.tsinghua.edu.cn/ubuntu https://mirrors.ustc.edu.cn/ubuntu; do
		if curl -fsSL --connect-timeout 5 --max-time 12 "$candidate/dists/$rel/InRelease" -o /dev/null 2>/dev/null; then
			mirror=$candidate
			break
		fi
	done
	[[ -n $mirror ]] || die 'Foreign sources are unreachable and no tested China mirror is reachable; check proxy/network and retry'
	ok "Selected reachable mirror: $mirror"
	if ((DRY_RUN)); then
		info "[dry-run] Would temporarily use $mirror"
		return
	fi
	mkdir -p "$BACKUP_DIR/apt" "$BACKUP_ROOT" /etc/apt/sources.list.d
	[[ ! -e /etc/apt/sources.list ]] || cp -a /etc/apt/sources.list "$BACKUP_DIR/apt/"
	[[ ! -d /etc/apt/sources.list.d ]] || cp -a /etc/apt/sources.list.d "$BACKUP_DIR/apt/"
	printf '%s\n' "$TIMESTAMP" >"$BACKUP_ROOT/latest"
	local f
	shopt -s nullglob
	for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list; do
		[[ -f $f ]] || continue
		sed -i -E '/^[[:space:]]*deb .*ubuntu\.com|^[[:space:]]*deb .*\/ubuntu([[:space:]\/]|$)/s/^/# temporarily-disabled-by-embed-env /' "$f"
	done
	for f in /etc/apt/sources.list.d/*.sources; do
		[[ -f $f ]] || continue
		if grep -Eqi 'URIs:.*(ubuntu\.com|/ubuntu)' "$f"; then mv "$f" "$f.embed-env-disabled"; fi
	done
	shopt -u nullglob
	cat >/etc/apt/sources.list.d/embed-env-temporary-mirror.list <<EOF_MIRROR
deb $mirror/ $rel main restricted universe multiverse
deb $mirror/ $rel-updates main restricted universe multiverse
deb $mirror/ $rel-backports main restricted universe multiverse
deb $mirror/ $rel-security main restricted universe multiverse
EOF_MIRROR
	MIRROR_ACTIVE=1
}
restore_temporary_mirror() {
	((MIRROR_ACTIVE)) || return 0
	rm -f /etc/apt/sources.list.d/embed-env-temporary-mirror.list
	local f
	shopt -s nullglob
	for f in /etc/apt/sources.list.d/*.sources.embed-env-disabled; do mv "$f" "${f%.embed-env-disabled}"; done
	shopt -u nullglob
	[[ ! -e $BACKUP_DIR/apt/sources.list ]] || cp -a "$BACKUP_DIR/apt/sources.list" /etc/apt/sources.list
	if [[ -d $BACKUP_DIR/apt/sources.list.d ]]; then
		rm -rf /etc/apt/sources.list.d
		cp -a "$BACKUP_DIR/apt/sources.list.d" /etc/apt/
	fi
	apt-get update || warn 'Could not refresh APT indexes after restoring the original sources'
	ok 'Temporary mirror removed and original APT sources restored'
}
apt_base() {
	is_done base && {
		ok 'Base setup already completed'
		return
	}
	run 'Update APT package indexes' apt-get update
	a=(build-essential git wget curl ca-certificates lsb-release gnupg cmake ninja-build pkg-config python3 python3-pip python3-venv bison flex bc libssl-dev libelf-dev libncurses-dev dwarves gdb-multiarch strace file unzip zip xz-utils locales)
	[[ $OS_CODENAME != focal ]] || a+=(python3-distutils)
	apt_install "${a[@]}"
	mark_done base
}
toolchains() {
	is_native && {
		ok 'Native mode: skipping cross-compilers'
		return
	}
	if [[ $TOOLCHAIN_SOURCE == arm-official ]]; then
		want_arch riscv && die 'arm-official supports ARM/ARM64 only; use apt for RISC-V'
		local ver=13.2.Rel1 base="https://developer.arm.com/-/media/Files/downloads/gnu/$ver/binrel" dest=/opt/arm-gnu-toolchain
		local k url tgz
		mkdir -p "$dest"
		for k in arm arm64; do
			want_arch "$k" || continue
			if [[ $k == arm ]]; then url="$base/arm-gnu-toolchain-$ver-x86_64-arm-none-linux-gnueabihf.tar.xz"; else url="$base/arm-gnu-toolchain-$ver-x86_64-aarch64-none-linux-gnu.tar.xz"; fi
			tgz="/tmp/${url##*/}"
			run "Download ARM $k toolchain" wget -O "$tgz" "$url"
			run "Extract ARM $k toolchain" tar -xf "$tgz" -C "$dest"
		done
		((DRY_RUN)) || { printf 'export PATH="%s:$PATH"\n' "$dest"/*/bin >/etc/profile.d/arm-gnu-toolchain.sh; }
		return
	fi
	local -a p=()
	want_arch arm && p+=(gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf)
	want_arch arm64 && p+=(gcc-aarch64-linux-gnu g++-aarch64-linux-gnu)
	if want_arch riscv; then
		[[ $OS_CODENAME != focal ]] || die 'Ubuntu 20.04 repositories do not provide a supported RISC-V cross-compiler; upgrade or remove riscv'
		p+=(gcc-riscv64-linux-gnu g++-riscv64-linux-gnu)
	fi
	((${#p[@]})) && apt_install "${p[@]}"
}
optional_tools() {
	if ((WITH_UBOOT_TOOLS)); then is_done uboot || {
		apt_install u-boot-tools device-tree-compiler libssl-dev kmod cpio rsync
		mark_done uboot
	}; fi
	if ((WITH_QEMU)); then is_done qemu || {
		apt_install qemu-system-arm qemu-system-aarch64 qemu-utils
		[[ $OS_CODENAME != focal ]] || warn 'Focal provides an older QEMU version'
		mark_done qemu
	}; fi
	if ((WITH_YOCTO_DEPS)); then is_done yocto || {
		local sdl=libsdl1.2-dev
		[[ $OS_CODENAME != noble ]] || sdl=libsdl2-dev
		local -a p=(gawk wget git diffstat unzip texinfo gcc chrpath socat cpio python3 python3-pip python3-pexpect xz-utils debianutils iputils-ping python3-git python3-jinja2 libegl1-mesa "$sdl" pylint xterm python3-subunit mesa-common-dev zstd liblz4-tool)
		[[ $OS_CODENAME != focal ]] || p+=(python3-distutils)
		apt_install "${p[@]}"
		if ((DRY_RUN == 0)); then
			locale-gen en_US.UTF-8
			update-locale LANG=en_US.UTF-8
		fi
		[[ $OS_CODENAME != noble ]] || warn 'Ubuntu 24.04 Python 3.12 generally requires a newer Yocto branch'
		[[ $OS_CODENAME != focal ]] || warn 'On Ubuntu 20.04, use a Yocto branch compatible with Python 3.8'
		mark_done yocto
	}; fi
	is_done serial || {
		apt_install minicom picocom usbutils openocd
		if ((DRY_RUN == 0)); then
			local u=${SUDO_USER:-root}
			id -nG "$u" | grep -qw dialout || usermod -aG dialout "$u"
		fi
		mark_done serial
	}
}
install_ros() {
	[[ $MIRROR_MODE == auto || $MIRROR_MODE == never ]] || die '--mirror must be auto or never'
	[[ $WITH_ROS == no ]] && return
	local d=$WITH_ROS
	[[ $d != auto ]] || d=$(ros_for_os)
	case "$d:$OS_CODENAME" in noetic:focal | foxy:focal | humble:jammy | jazzy:noble) ;; *) die "ROS $d is incompatible with Ubuntu $OS_CODENAME; use focal with noetic or foxy, jammy with humble, or noble with jazzy" ;; esac
	local existing="" entry
	if [[ -d /opt/ros ]]; then
		for entry in /opt/ros/*; do
			[[ -d $entry ]] || continue
			[[ -z $existing ]] || die "Multiple ROS installations found under /opt/ros; review them manually before installing"
			existing=${entry##*/}
		done
	fi
	if [[ -n $existing ]]; then
		[[ $existing == "$d" ]] || die "ROS $existing is already installed under /opt/ros, but ROS $d was requested; choose the existing distro or review/remove it manually"
		ok "ROS $d already exists under /opt/ros; skipping ROS installation"
		return
	fi
	warn 'The ROS repository requires network access; this script adds a separate ros2.list source file'
	run 'Configure ROS repository' bash -c 'set -e; install -d -m 0755 /etc/apt/keyrings; curl -fsSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key -o /etc/apt/keyrings/ros-archive-keyring.gpg; echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/ros-archive-keyring.gpg] http://packages.ros.org/ros2/ubuntu '"$OS_CODENAME"' main" > /etc/apt/sources.list.d/ros2.list; apt-get update'
	if [[ $d == noetic ]]; then apt_install ros-noetic-desktop-full python3-rosdep; else apt_install "ros-$d-desktop" python3-rosdep python3-colcon-common-extensions; fi
}
main() {
	parse_args "$@"
	((DRY_RUN)) || {
		mkdir -p "$LOG_DIR"
		touch "$LOG_FILE"
	}
	detect_os
	case $ACTION in status)
		status
		return
		;;
	restore)
		restore
		return
		;;
	esac
	need_root
	((DRY_RUN)) || {
		mkdir -p "$LOG_DIR"
		touch "$LOG_FILE"
	}
	info "Version=$SCRIPT_VERSION Ubuntu=$OS_VER/$OS_CODENAME arch=$ARCH_SET ROS=$WITH_ROS"
	backup
	check_network_and_mirror
	trap restore_temporary_mirror EXIT
	apt_base
	toolchains
	optional_tools
	install_ros
	ok 'Setup complete'
}
main "$@"
