#!/bin/bash
#==================================================================================
#
# This file is licensed under the terms of the GNU General Public
# License version 2. This program is licensed "as is" without any
# warranty of any kind, whether express or implied.
#
# This file is a part of the Rebuild Armbian
# https://github.com/ophub/amlogic-s9xxx-armbian
#
# Description: Run on Armbian, Compile the kernel.
# Copyright (C) 2021~ https://www.kernel.org
# Copyright (C) 2021~ https://github.com/unifreq
# Copyright (C) 2021~ https://github.com/ophub/amlogic-s9xxx-armbian
#
# Command: armbian-kernel
# Command optional parameters please refer to the source code repository
#
#================================= Functions list =================================
#
# error_msg           : Output error message and exit
# log_to_file         : Log kernel compilation output to a file
#
# init_var            : Initialize all variables
# toolchain_check     : Check and install the toolchain
# query_version       : Query the latest kernel version
# apply_patch         : Apply custom kernel patches
# get_kernel_source   : Get the kernel source code
# get_kernel_config   : Get the kernel config files
#
# collect_headers     : Collect kernel headers for building modules
# compile_env         : Set up the kernel compilation environment
# compile_dtbs        : Compile the dtbs
# compile_kernel      : Compile the kernel
# generate_uinitrd    : Generate initrd.img and uInitrd
# packit_dtbs         : Package dtbs files
# packit_kernel       : Package boot, modules, and header files
# create_debs_image   : Create deb packages for linux-image
# create_debs_libc    : Create deb packages for linux-libc-dev
# create_debs_headers : Create deb packages for linux-headers
# create_debs_dtb     : Create deb packages for linux-dtb
# create_debs         : Create all deb packages
# compile_selection   : Choose to compile dtbs or all kernels
# clean_tmp           : Clean up temporary files
#
# loop_recompile      : Loop to compile kernels
#
#========================= Set make environment variables =========================
#
# Related file storage path
current_path="${PWD}"
compile_path="${current_path}/compile-kernel"
config_path="${compile_path}/tools/config"
script_path="${compile_path}/tools/script"
kernel_patch_path="${compile_path}/tools/patch"
kernel_path="${compile_path}/kernel"
output_path="${compile_path}/output"
[[ -d "${kernel_path}" ]] || mkdir -p ${kernel_path}
[[ -d "${output_path}" ]] || mkdir -p ${output_path}

# Set the temporary backup path for the current system kernel
tmp_backup_path="/ddbr/tmp"
boot_backup_path="${tmp_backup_path}/boot"
modules_backup_path="${tmp_backup_path}/modules"

# Set the system file path to be used
arch_info="$(uname -m)"
host_release="$(cat /etc/os-release 2>/dev/null | grep '^VERSION_CODENAME=.*' | cut -d"=" -f2)"
initramfs_conf="/etc/initramfs-tools/update-initramfs.conf"
ophub_release_file="/etc/ophub-release"

# Set the default for downloading kernel sources from github.com
repo_owner="unifreq"
repo_branch="main"
build_kernel=("6.12.y" "6.18.y")
all_kernel=("5.10.y" "5.15.y" "6.1.y" "6.6.y" "6.12.y" "6.18.y")
# Set whether to use the latest kernel, options: [ true / false ]
auto_kernel="true"
# Set whether to apply custom kernel patches, options: [ true / false ]
auto_patch="false"
# Set custom signature for the kernel
custom_name="-ophub"
pkg_maintainer="ophub <noreply@ophub.org>"
# Set the kernel compile object, options: [ dtbs / all ]
package_list="all"
# Set whether to append a custom signature suffix to the kernel package name, options: [ true / false ]
generate_name_suffix="false"
# Set the compression format, options: [ gzip / lzma / xz / zstd ]
compress_format="gzip"
# Set whether to clear ccache before compiling the kernel, options: [ true / false ]
ccache_clear="false"
# Set whether to automatically delete the source code after the kernel is compiled
delete_source="false"
# Set make log silent output, options: [ true / false ]
silent_log="false"
# Set whether to log compilation output to file, options: [ true / false ]
enable_log="false"
output_logfile="/var/log/kernel_compile_$(date +%Y-%m-%d_%H-%M-%S).log"

# Set the kernel configuration download repository, branch and path
kernel_config_repo="https://github.com/ophub/kernel"
kernel_config_repo_branch="main"
kernel_config_path="kernel-config/release"
# Set the kernel config tag directory, options: [ stable / rk3588 / rk35xx / h6 ]
config_flavor="stable"
config_download="false"

# Compile toolchain download mirror, run on Armbian
dev_repo="https://github.com/ophub/kernel/releases/download/toolchain"
# Arm GNU Toolchain source: https://gitlab.arm.com/tooling/gnu-toolchains-for-arm
gun_file="arm-gnu-toolchain-15.3.rel2-aarch64-aarch64-none-linux-gnu.tar.xz"
# Set the toolchain path
toolchain_path="/usr/local/toolchain"
# Set the default cross-compilation toolchain: [ clang / gcc / gcc-15.3, gcc-15.3.rel1, etc. ]
toolchain_name="gcc"

# CCACHE Configuration
# Force specific cache directory (Override defaults)
export CCACHE_DIR="/root/.ccache"
# Rewrite absolute paths to relative (Enable Host/Docker sharing)
export CCACHE_BASEDIR="${compile_path}"
export CCACHE_NOHASHDIR="true"
# Check compiler by content hash, not modification time
export CCACHE_SLOPPINESS="time_macros,file_macro,include_file_ctime,include_file_mtime,system_headers,locale"
export CCACHE_COMPILERCHECK="content"

# Set font color
STEPS="[\033[95m STEPS \033[0m]"
INFO="[\033[94m INFO \033[0m]"
SUCCESS="[\033[92m SUCCESS \033[0m]"
WARNING="[\033[93m WARNING \033[0m]"
ERROR="[\033[91m ERROR \033[0m]"
#
#==================================================================================

error_msg() {
    echo -e " ${ERROR} ${1}"
    exit 1
}

log_to_file() {
    echo -e "${STEPS} Initializing kernel compilation log..."

    if touch "${output_logfile}" 2>/dev/null; then
        echo -e "${INFO} Kernel compilation log will be saved to: [ ${output_logfile} ]"
        exec &> >(tee -a "${output_logfile}")
    else
        echo -e "${WARNING} Failed to create log file [ ${output_logfile} ]. Logging to console only."
    fi
}

init_var() {
    echo -e "${STEPS} Initializing variables..."

    # If it is followed by [ : ], it means that the option requires a parameter value
    local options="k:a:n:g:m:p:r:t:c:d:s:z:l:f:h:i:"
    parsed_args=$(getopt -o "${options}" -- "${@}")
    [[ ${?} -ne 0 ]] && error_msg "Parameter parsing failed."
    eval set -- "${parsed_args}"

    while true; do
        case "${1}" in
        -k | --Kernel)
            if [[ -n "${2}" ]]; then
                if [[ "${2}" == "all" ]]; then
                    build_kernel=(${all_kernel[@]})
                else
                    oldIFS="${IFS}"
                    IFS="_"
                    build_kernel=(${2})
                    IFS="${oldIFS}"
                fi
                shift 2
            else
                error_msg "Invalid -k parameter [ ${2} ]!"
            fi
            ;;
        -f | --configFlavor)
            if [[ -n "${2}" ]]; then
                config_flavor="${2}"
                config_download="true"
                shift 2
            else
                error_msg "Invalid -f parameter [ ${2} ]!"
            fi
            ;;
        -a | --AutoKernel)
            if [[ -n "${2}" ]]; then
                auto_kernel="${2}"
                shift 2
            else
                error_msg "Invalid -a parameter [ ${2} ]!"
            fi
            ;;
        -n | --customName)
            if [[ -n "${2}" ]]; then
                custom_name="${2// /}"
                [[ -n "${custom_name}" ]] || custom_name="-ophub"
                [[ "${custom_name:0:1}" != "-" ]] && custom_name="-${custom_name}"
                shift 2
            else
                error_msg "Invalid -n parameter [ ${2} ]!"
            fi
            ;;
        -g | --GenerateNameSuffix)
            if [[ -n "${2}" ]]; then
                generate_name_suffix="${2}"
                shift 2
            else
                error_msg "Invalid -g parameter [ ${2} ]!"
            fi
            ;;
        -m | --MakePackage)
            if [[ -n "${2}" ]]; then
                package_list="${2}"
                shift 2
            else
                error_msg "Invalid -m parameter [ ${2} ]!"
            fi
            ;;
        -p | --AutoPatch)
            if [[ -n "${2}" ]]; then
                auto_patch="${2}"
                shift 2
            else
                error_msg "Invalid -p parameter [ ${2} ]!"
            fi
            ;;
        -r | --Repository)
            if [[ -n "${2}" ]]; then
                repo_owner="${2}"
                shift 2
            else
                error_msg "Invalid -r parameter [ ${2} ]!"
            fi
            ;;
        -t | --Toolchain)
            if [[ -n "${2}" ]]; then
                toolchain_name="${2}"
                shift 2
            else
                error_msg "Invalid -t parameter [ ${2} ]!"
            fi
            ;;
        -z | --CompressFormat)
            if [[ -n "${2}" ]]; then
                compress_format="${2}"
                shift 2
            else
                error_msg "Invalid -z parameter [ ${2} ]!"
            fi
            ;;
        -d | --DeleteSource)
            if [[ -n "${2}" ]]; then
                delete_source="${2}"
                shift 2
            else
                error_msg "Invalid -d parameter [ ${2} ]!"
            fi
            ;;
        -s | --SilentLog)
            if [[ -n "${2}" ]]; then
                silent_log="${2}"
                shift 2
            else
                error_msg "Invalid -s parameter [ ${2} ]!"
            fi
            ;;
        -c | --CcacheClear)
            if [[ -n "${2}" ]]; then
                ccache_clear="${2}"
                shift 2
            else
                error_msg "Invalid -c parameter [ ${2} ]!"
            fi
            ;;
        -l | --EnableLog)
            if [[ -n "${2}" ]]; then
                enable_log="${2}"
                shift 2
            else
                error_msg "Invalid -l parameter [ ${2} ]!"
            fi
            ;;
        # Ignore parameters used by the host system
        -h | -i)
            if [[ -n "${2}" ]]; then
                shift 2
            else
                error_msg "Invalid ${1} parameter [ ${2} ]!"
            fi
            ;;
        --)
            shift
            break
            ;;
        *)
            [[ -n "${1}" ]] && error_msg "Invalid option [ ${1} ]!"
            break
            ;;
        esac
    done

    # Receive the value entered by the [ -r ] parameter
    # Example: owner/repo@branch, owner@branch, owner/repo, owner, etc.
    input_r_value="${repo_owner//https\:\/\/github\.com\//}"
    code_owner="$(echo "${input_r_value}" | awk -F '@' '{print $1}' | awk -F '/' '{print $1}')"
    code_repo="$(echo "${input_r_value}" | awk -F '@' '{print $1}' | awk -F '/' '{print $2}')"
    code_branch="$(echo "${input_r_value}" | awk -F '@' '{print $2}')"
    #
    [[ -n "${code_owner}" ]] || error_msg "The [ -r ] parameter is invalid."
    [[ -n "${code_branch}" ]] || code_branch="${repo_branch}"

    # Set the gcc version code. supported option formats: gcc-15.3, gcc-15.3.rel1
    if [[ "${toolchain_name}" =~ ^gcc-[0-9]+\.[0-9]+(\.rel[0-9]+)?$ ]]; then
        gcc_version_code="${toolchain_name#gcc-}"

        if [[ "${gcc_version_code}" =~ rel ]]; then
            gcc_rel_suffix=""
        else
            gcc_rel_suffix=".rel1"
        fi

        gun_file="arm-gnu-toolchain-${gcc_version_code}${gcc_rel_suffix}-aarch64-aarch64-none-linux-gnu.tar.xz"
    fi

    # Set compilation parameters
    export SRC_ARCH="arm64"
    export LOCALVERSION="${custom_name}"

    # Get Armbian PLATFORM value
    PLATFORM="$(cat ${ophub_release_file} 2>/dev/null | grep -E "^PLATFORM=.*" | cut -d"'" -f2)"
    [[ -n "${PLATFORM}" ]] && echo -e "${INFO} Armbian PLATFORM: [ ${PLATFORM} ]"
}

toolchain_check() {
    cd ${current_path}
    echo -e "${STEPS} Checking the toolchain for kernel compilation..."

    # Install dependencies
    sudo apt-get -qq update
    sudo apt-get -qq install -y $(cat compile-kernel/tools/script/armbian-compile-kernel-depends)

    echo -e "${INFO} Configuring Git for large file downloads..."
    git config --global http.postBuffer 524288000
    git config --global core.compression 0
    git config --global http.version HTTP/1.1

    echo -e "${INFO} Checking and installing the [ ${toolchain_name} ] toolchain..."
    # Set the default path
    path_os_variable="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games:/usr/local/games:/snap/bin"

    # Download the cross-compilation toolchain: [ clang / gcc ]
    [[ -d "/etc/apt/sources.list.d" ]] || mkdir -p /etc/apt/sources.list.d
    if [[ "${toolchain_name}" == "clang" ]]; then
        # Install LLVM
        echo -e "${INFO} Installing the LLVM toolchain..."
        sudo apt-get -qq install -y lsb-release software-properties-common gnupg
        curl -fsSL https://apt.llvm.org/llvm.sh | sudo bash -s all
        [[ "${?}" -eq "0" ]] || error_msg "LLVM installation failed."

        # Set cross compilation parameters
        export PATH="${path_os_variable}"
        export CROSS_COMPILE="aarch64-linux-gnu-"
        export CC="ccache clang"
        export LD="ld.lld"
        export MFLAGS=" LLVM=1 LLVM_IAS=1 "
    else
        # Download Arm GNU Toolchain
        [[ -d "${toolchain_path}" ]] || mkdir -p ${toolchain_path}
        if [[ ! -d "${toolchain_path}/${gun_file//.tar.xz/}/bin" ]]; then
            echo -e "${INFO} Downloading the ARM GNU toolchain [ ${gun_file} ]..."

            # Download the ARM GNU toolchain. If it fails, wait 1 minute and try again, try 10 times.
            for i in {1..10}; do
                curl -fsSL "${dev_repo}/${gun_file}" -o "${toolchain_path}/${gun_file}"
                [[ "${?}" -eq "0" ]] && break || sleep 60
            done
            [[ "${?}" -eq "0" ]] || error_msg "GNU toolchain file download failed."

            # Decompress the ARM GNU toolchain
            tar -xJf "${toolchain_path}/${gun_file}" -C "${toolchain_path}" || error_msg "Failed to extract the ARM GNU toolchain."
            rm -f ${toolchain_path}/${gun_file}

            # List and check directory names, and change them all to lowercase
            for dir in $(ls ${toolchain_path}); do
                if [[ -d "${toolchain_path}/${dir}" && "${dir}" != "${dir,,}" ]]; then
                    mv -f ${toolchain_path}/${dir} ${toolchain_path}/${dir,,}
                fi
            done
            [[ -d "${toolchain_path}/${gun_file//.tar.xz/}/bin" ]] || error_msg "The gcc is not set!"
        fi

        # Add ${PATH} variable
        path_gcc="${toolchain_path}/${gun_file//.tar.xz/}/bin:${path_os_variable}"
        export PATH="${path_gcc}"

        # Set cross compilation parameters
        export CROSS_COMPILE="${toolchain_path}/${gun_file//.tar.xz/}/bin/aarch64-none-linux-gnu-"
        export CC="ccache ${CROSS_COMPILE}gcc"
        export LD="${CROSS_COMPILE}ld.bfd"
        export MFLAGS=""
    fi

    # Setup ccache
    echo -e "${INFO} Setting up ccache..."
    ccache -M 10G 2>/dev/null
    ccache -z 2>/dev/null
}

query_version() {
    cd ${current_path}
    echo -e "${STEPS} Querying the latest kernel version..."

    # Set empty array
    tmp_arr_kernels=()

    # Query the latest kernel in a loop
    i=1
    for KERNEL_VAR in ${build_kernel[@]}; do
        echo -e "${INFO} (${i}) Auto query the latest kernel version of the same series for [ ${KERNEL_VAR} ]"
        # Identify the kernel mainline
        MAIN_LINE="$(echo ${KERNEL_VAR} | awk -F '.' '{print $1"."$2}')"

        if [[ -z "${code_repo}" ]]; then linux_repo="linux-${MAIN_LINE}.y"; else linux_repo="${code_repo}"; fi
        github_kernel_repo="${code_owner}/${linux_repo}/${code_branch}"
        github_kernel_ver="https://raw.githubusercontent.com/${github_kernel_repo}/Makefile"
        # latest_version="125"
        latest_version="$(curl -fsSL -m 20 ${github_kernel_ver} 2>/dev/null | grep -oE "^SUBLEVEL = .*" | head -n 1 | grep -oE '[0-9]{1,3}')"
        if [[ -n "${latest_version}" ]]; then
            tmp_arr_kernels[${i}]="${MAIN_LINE}.${latest_version}"
        else
            error_msg "Failed to query the kernel version in [ github.com/${github_kernel_repo} ]"
        fi
        echo -e "${INFO} (${i}) [ ${tmp_arr_kernels[$i]} ] is github.com/${github_kernel_repo} latest kernel. \n"

        ((i++))
    done

    # Reset the kernel array to the latest kernel version
    unset build_kernel
    build_kernel="${tmp_arr_kernels[@]}"
}

apply_patch() {
    cd ${current_path}
    echo -e "${STEPS} Applying custom kernel patches..."

    # Avoid iterating over a literal [ *.patch ] when no patch files are present.
    shopt -s nullglob

    # Apply the common kernel patches
    if [[ -d "${kernel_patch_path}/common-kernel-patches" ]]; then
        echo -e "${INFO} Copying common kernel patches..."
        rm -f ${kernel_path}/${local_kernel_path}/*.patch
        cp -vf "${kernel_patch_path}/common-kernel-patches"/*.patch -t "${kernel_path}/${local_kernel_path}" 2>/dev/null || true

        cd ${kernel_path}/${local_kernel_path}
        for file in *.patch; do
            echo -e "${INFO} Applying kernel patch file: [ ${file} ]"
            patch -p1 <"${file}" || echo -e "${WARNING} Failed to apply the patch, skipping."
        done
        rm -f *.patch
    else
        echo -e "${INFO} No common kernel patches found, skipping."
    fi

    # Apply the dedicated kernel patches
    if [[ -d "${kernel_patch_path}/${local_kernel_path}" ]]; then
        echo -e "${INFO} Copying [ ${local_kernel_path} ] version dedicated kernel patches..."
        rm -f ${kernel_path}/${local_kernel_path}/*.patch
        cp -vf "${kernel_patch_path}/${local_kernel_path}"/*.patch -t "${kernel_path}/${local_kernel_path}" 2>/dev/null || true

        cd ${kernel_path}/${local_kernel_path}
        for file in *.patch; do
            echo -e "${INFO} Applying kernel patch file: [ ${file} ]"
            patch -p1 <"${file}" || echo -e "${WARNING} Failed to apply the patch, skipping."
        done
        rm -f *.patch
    else
        echo -e "${INFO} No [ ${local_kernel_path} ] version dedicated kernel patches found, skipping."
    fi

    shopt -u nullglob
}

get_kernel_source() {
    cd ${current_path}
    echo -e "${STEPS} Downloading the kernel source code..."

    [[ -d "${kernel_path}" ]] || mkdir -p ${kernel_path}

    if [[ ! -d "${kernel_path}/${local_kernel_path}" ]]; then
        echo -e "${INFO} Cloning from [ https://github.com/${server_kernel_repo} -b ${code_branch} ]"

        # Clone the latest kernel source code. If it fails, wait 1 minute and try again, try 10 times.
        for i in {1..10}; do
            git clone -q --single-branch --depth=1 --branch=${code_branch} https://github.com/${server_kernel_repo} ${kernel_path}/${local_kernel_path}
            [[ "${?}" -eq "0" ]] && break || sleep 60
        done
        [[ "${?}" -eq "0" ]] || error_msg "[ https://github.com/${server_kernel_repo} ] Clone failed."
    else
        # Get a local kernel version
        local_makefile="${kernel_path}/${local_kernel_path}/Makefile"
        local_makefile_version="$(cat ${local_makefile} | grep -oE "VERSION =.*" | head -n 1 | grep -oE '[0-9]{1,3}')"
        local_makefile_patchlevel="$(cat ${local_makefile} | grep -oE "PATCHLEVEL =.*" | head -n 1 | grep -oE '[0-9]{1,3}')"
        local_makefile_sublevel="$(cat ${local_makefile} | grep -oE "SUBLEVEL =.*" | head -n 1 | grep -oE '[0-9]{1,3}')"

        # Local version and server version comparison
        if [[ "${auto_kernel}" =~ ^(true|yes)$ ]] && [[ "${kernel_sub}" -gt "${local_makefile_sublevel}" ]]; then
            # Pull the latest source code of the server
            cd ${kernel_path}/${local_kernel_path}
            git checkout ${code_branch} && git reset --hard origin/${code_branch} && git pull
            unset kernel_version
            kernel_version="${local_makefile_version}.${local_makefile_patchlevel}.${kernel_sub}"
            echo -e "${INFO} Synchronize the upstream source code, compile the kernel version [ ${kernel_version} ]."
        else
            # Reset to local kernel version number
            unset kernel_version
            kernel_version="${local_makefile_version}.${local_makefile_patchlevel}.${local_makefile_sublevel}"
            echo -e "${INFO} Use local source code, compile the kernel version [ ${kernel_version} ]."
        fi
    fi

    # Remove the local version number
    rm -f ${kernel_path}/${local_kernel_path}/localversion

    # Apply custom kernel patches
    [[ "${auto_patch}" =~ ^(true|yes)$ ]] && apply_patch
}

get_kernel_config() {
    echo -e "${STEPS} Downloading the kernel config files..."

    # Check if the kernel config file already exists
    if [[ -s "${config_path}/config-${kernel_verpatch}" && "${config_download}" == "false" ]]; then
        echo -e "${INFO} The kernel config file [ config-${kernel_verpatch} ] already exists, skipping download."
        echo -e "${INFO} Config files: \n$(ls -lh ${config_path}/ 2>/dev/null)"
        return
    fi

    # Download the kernel config files
    tmp_path="$(mktemp -d)"
    for i in {1..10}; do
        git clone --quiet --single-branch --depth=1 --branch=${kernel_config_repo_branch} ${kernel_config_repo} ${tmp_path}
        [[ "${?}" -eq 0 ]] && break || sleep 60
    done
    [[ "${?}" -eq 0 ]] || error_msg "Failed to clone the [ ${kernel_config_repo} ] repository."

    rm -rf ${config_path}/*
    cp -f "${tmp_path}/${kernel_config_path}/${config_flavor}"/config-* "${config_path}/"
    [[ "${?}" -eq 0 ]] || error_msg "Failed to copy the kernel config file."
    echo -e "${INFO} Kernel config files [ ${config_flavor} ] downloaded to [ ${config_path} ]."
    echo -e "${INFO} Config files: \n$(ls -lh ${config_path}/ 2>/dev/null)"
}

collect_headers() {
    cd ${kernel_path}/${local_kernel_path}

    # Set headers files list
    head_list="$(mktemp)"
    (
        find . arch/${SRC_ARCH} -maxdepth 1 -name Makefile\*
        find include scripts -type f -o -type l
        find arch/${SRC_ARCH} -name Kbuild.platforms -o -name Platform
        find $(find arch/${SRC_ARCH} -name include -o -name scripts -type d) -type f
    ) >${head_list}

    # Set object files list
    obj_list="$(mktemp)"
    {
        [[ -n "$(grep "^CONFIG_OBJTOOL=y" include/config/auto.conf 2>/dev/null)" ]] && echo "tools/objtool/objtool"
        find arch/${SRC_ARCH}/include Module.symvers include scripts -type f
        [[ -n "$(grep "^CONFIG_GCC_PLUGINS=y" include/config/auto.conf 2>/dev/null)" ]] && find scripts/gcc-plugins -name \*.so
    } >${obj_list}

    # Install related files to the specified directory
    set -o pipefail
    tar --exclude '*.orig' -c -f - -C "${kernel_path}/${local_kernel_path}" -T "${head_list}" | tar -xf - -C "${output_path}/header" || error_msg "Failed to collect kernel header file lists."
    tar --exclude '*.orig' -c -f - -T "${obj_list}" | tar -xf - -C "${output_path}/header" || error_msg "Failed to collect kernel headers."
    set +o pipefail

    # Copy the necessary files to the specified directory
    cp -af include/config "${output_path}/header/include" || error_msg "Failed to copy kernel include/config."
    cp -af include/generated "${output_path}/header/include" || error_msg "Failed to copy generated kernel includes."
    cp -af "arch/${SRC_ARCH}/include/generated" "${output_path}/header/arch/${SRC_ARCH}/include" || error_msg "Failed to copy generated architecture includes."
    cp -af .config Module.symvers "${output_path}/header" || error_msg "Failed to copy kernel configuration headers."

    # Delete temporary files
    rm -f ${head_list} ${obj_list}
}

compile_env() {
    cd ${current_path}
    echo -e "${STEPS} Checking local compilation environment..."

    # Get kernel output name
    kernel_outname="${kernel_version}${custom_name}"
    echo -e "${INFO} Compile kernel output name [ ${kernel_outname} ]. \n"

    # Set package version and architecture
    pkg_version="${kernel_version}"
    pkg_arch="arm64"
    pkg_revision="1"
    deb_path="${output_path}/deb-${kernel_version}"

    # Create a temp directory
    rm -rf ${output_path}/{boot/,dtb/,modules/,header/,libc_headers/,${kernel_version}/,deb-${kernel_version}/} || true
    mkdir -p ${output_path}/{boot/,dtb/{allwinner/,amlogic/,rockchip/},modules/,header/,libc_headers/,${kernel_version}/,deb-${kernel_version}/}

    cd ${kernel_path}/${local_kernel_path}
    echo -e "${STEPS} Setting compilation parameters..."

    # Show variable
    echo -e "${INFO} ARCH: [ ${SRC_ARCH} ]"
    echo -e "${INFO} LOCALVERSION: [ ${LOCALVERSION} ]"
    echo -e "${INFO} CROSS_COMPILE: [ ${CROSS_COMPILE} ]"
    echo -e "${INFO} CC: [ ${CC} ]"
    echo -e "${INFO} LD: [ ${LD} ]"

    # Set generic make string
    MAKE_SET_STRING=" ARCH=${SRC_ARCH} CROSS_COMPILE=${CROSS_COMPILE} ${MFLAGS} LOCALVERSION=${LOCALVERSION} "

    # Make clean/mrproper (this always removes any existing .config)
    make ${MAKE_SET_STRING} CC="${CC}" LD="${LD}" mrproper

    # Clear ccache if enabled
    [[ "${ccache_clear}" =~ ^(true|yes)$ ]] && {
        echo -e "${INFO} Clear ccache before compiling the kernel..."
        ccache -C 2>/dev/null
    }

    # Install kernel config template (mrproper above always wipes the previous .config)
    [[ -s "${config_path}/config-${kernel_verpatch}" ]] || error_msg "Missing [ config-${kernel_verpatch} ] template!"
    echo -e "${INFO} Copy [ ${config_path}/config-${kernel_verpatch} ] to [ .config ]"
    cp -f "${config_path}/config-${kernel_verpatch}" .config || error_msg "Failed to copy the kernel configuration."
    # Clear kernel signature
    sed -i "s|CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION=\"\"|" .config

    # Enable/Disabled Linux Kernel Clang LTO
    [[ "${toolchain_name}" == "clang" ]] && {
        kernel_x="$(echo "${kernel_version}" | cut -d '.' -f1)"
        kernel_y="$(echo "${kernel_version}" | cut -d '.' -f2)"
        if [[ "${kernel_x}" -ge "6" ]] || [[ "${kernel_x}" -eq "5" && "${kernel_y}" -ge "12" ]]; then
            scripts/config -e LTO_CLANG_THIN
        else
            scripts/config -d LTO_CLANG_THIN
        fi

        # Add RUST support for version 6.1.y and later versions
        if [[ "${kernel_x}" -gt 6 ]] || [[ "${kernel_x}" -eq 6 && "${kernel_y}" -ge 1 ]]; then
            echo -e "${INFO} Kernel version [ ${kernel_version} ] requires RUST. Preparing the environment..."
            # Reuse the existing rustup installation across kernels and re-runs to avoid
            # re-downloading the toolchain every time the loop iterates.
            if [[ ! -x "${HOME}/.cargo/bin/rustup" ]]; then
                curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
            fi
            export PATH="${HOME}/.cargo/bin:${PATH}"

            echo -e "${INFO} Setting Rust toolchain to version required by the kernel..."
            rustup override set $(scripts/min-tool-version.sh rustc)

            echo -e "${INFO} Adding rust-src component..."
            rustup component add rust-src

            echo -e "${INFO} Installing correct bindgen version..."
            BINDGEN_VERSION="$(scripts/min-tool-version.sh bindgen 2>/dev/null || echo "0.65.1")"
            installed_bindgen="$(bindgen --version 2>/dev/null | awk '{print $2}')"
            if [[ "${installed_bindgen}" != "${BINDGEN_VERSION}" ]]; then
                cargo uninstall bindgen-cli bindgen >/dev/null 2>&1 || true
                cargo install --locked --version "${BINDGEN_VERSION}" bindgen-cli 2>/dev/null || cargo install --locked --version "${BINDGEN_VERSION}" bindgen
            fi

            echo -e "${INFO} Rust environment is ready. Enabling RUST support in kernel config..."
            scripts/config -e RUST
            scripts/config -e RUST_IS_AVAILABLE
        else
            echo -e "${INFO} Skip Rust environment configuration for kernel version [ ${kernel_version} ]"
        fi
    }

    # Make menuconfig
    #make ${MAKE_SET_STRING} CC="${CC}" LD="${LD}" menuconfig

    # Set max process
    PROCESS="$(($(nproc 2>/dev/null || echo 2) - 1))"
    [[ -z "${PROCESS}" || "${PROCESS}" -lt "1" ]] && PROCESS="1" && echo "PROCESS: 1"
}

compile_dtbs() {
    cd ${kernel_path}/${local_kernel_path}

    # Make dtbs
    echo -e "${STEPS} Compiling dtbs [ ${local_kernel_path} ]..."
    if make ${MAKE_SET_STRING} CC="${CC}" LD="${LD}" dtbs -j${PROCESS}; then
        echo -e "${SUCCESS} The dtbs compiled successfully."
    else
        error_msg "dtbs compilation failed."
    fi
}

compile_kernel() {
    cd ${kernel_path}/${local_kernel_path}

    # Set the make log silent output
    [[ "${silent_log}" =~ ^(true|yes)$ ]] && silent_print="-s" || silent_print=""

    # Make kernel
    echo -e "${STEPS} Compiling kernel [ ${local_kernel_path} ]..."
    make ${silent_print} ${MAKE_SET_STRING} CC="${CC}" LD="${LD}" Image modules dtbs -j${PROCESS}
    #make ${MAKE_SET_STRING} CC="${CC}" LD="${LD}" bindeb-pkg KDEB_COMPRESS=gzip KBUILD_DEBARCH=arm64 -j${PROCESS}
    [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} The kernel compiled successfully." || error_msg "Kernel compilation failed."

    # Install modules
    echo -e "${STEPS} Installing modules..."
    make ${silent_print} ${MAKE_SET_STRING} CC="${CC}" LD="${LD}" INSTALL_MOD_PATH=${output_path}/modules modules_install
    [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} Modules installed successfully." || error_msg "Modules installation failed."

    # Get the real kernel version from the installed modules, and adjust the kernel output name if necessary
    real_kver="$(ls -1 ${output_path}/modules/lib/modules/ 2>/dev/null | head -n 1)"
    if [[ -n "${real_kver}" && "${real_kver}" != "${kernel_outname}" ]]; then
        echo -e "${INFO} Adjusting kernel output name from [ ${kernel_outname} ] to [ ${real_kver} ] (per modules_install)."
        kernel_outname="${real_kver}"
    fi

    # Strip debug information
    STRIP="${CROSS_COMPILE}strip"
    if find ${output_path}/modules -name "*.ko" -print0 | xargs -0 "${STRIP}" --strip-debug 2>/dev/null; then
        echo -e "${SUCCESS} Modules stripped successfully."
    else
        echo -e "${WARNING} Modules stripping failed."
    fi

    # Collect kernel headers for building external modules
    echo -e "${STEPS} Collecting kernel headers..."
    collect_headers
    [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} Kernel headers collected successfully." || error_msg "Kernel headers collection failed."

    # Install libc headers (for linux-libc-dev package)
    echo -e "${STEPS} Installing libc headers..."
    make ${silent_print} ${MAKE_SET_STRING} CC="${CC}" LD="${LD}" INSTALL_HDR_PATH=${output_path}/libc_headers headers_install
    [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} Libc headers installed successfully." || error_msg "Libc headers installation failed."
}

generate_uinitrd() {
    cd ${current_path}
    echo -e "${STEPS} Initializing uInitrd generation environment..."

    # Backup current system files for /boot
    echo -e "${INFO} Backup the files in the [ ${boot_backup_path} ] directory."
    rm -rf ${boot_backup_path} && mkdir -p ${boot_backup_path}
    mv -f /boot/{config-*,initrd.img-*,System.map-*,vmlinuz-*,uInitrd*,*Image} -t ${boot_backup_path} 2>/dev/null
    # Copy /boot related files into armbian system
    [[ -d "/boot" ]] || mkdir -p /boot
    cp -f "${kernel_path}/${local_kernel_path}/System.map" "/boot/System.map-${kernel_outname}" || error_msg "Failed to copy System.map."
    cp -f "${kernel_path}/${local_kernel_path}/.config" "/boot/config-${kernel_outname}" || error_msg "Failed to copy the kernel configuration to /boot."
    cp -f "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/Image" "/boot/vmlinuz-${kernel_outname}" || error_msg "Failed to copy the kernel image to /boot."
    if [[ -z "${PLATFORM}" || "${PLATFORM}" =~ ^(rockchip|allwinner)$ ]]; then
        cp -f "/boot/vmlinuz-${kernel_outname}" /boot/Image || error_msg "Failed to copy the kernel Image."
    else
        cp -f "/boot/vmlinuz-${kernel_outname}" /boot/zImage || error_msg "Failed to copy the kernel zImage."
    fi
    #echo -e "${INFO} Kernel copy results in the [ /boot ] directory: \n$(ls -l /boot) \n"

    # Backup current system files for /usr/lib/modules
    echo -e "${INFO} Backup the files in the [ ${modules_backup_path} ] directory."
    rm -rf ${modules_backup_path} && mkdir -p ${modules_backup_path}
    mv -f /usr/lib/modules/$(uname -r) -t ${modules_backup_path} 2>/dev/null
    # Copy modules files
    [[ -d "/usr/lib/modules" ]] || mkdir -p /usr/lib/modules
    cp -af "${output_path}/modules/lib/modules/${kernel_outname}" -t /usr/lib/modules || error_msg "Failed to copy kernel modules."
    #echo -e "${INFO} Kernel copy results in the [ /usr/lib/modules ] directory: \n$(ls -l /usr/lib/modules) \n"

    # COMPRESS: [ gzip | lzma | xz | zstd | lz4 ]
    [[ "${compress_format}" =~ ^(gzip|lzma|xz|zstd|lz4)$ ]] || {
        echo -e "${WARNING} The compression format [ ${compress_format} ] is invalid, reset to [ gzip ] format."
        compress_format="gzip"
    }
    compress_initrd_file="/etc/initramfs-tools/initramfs.conf"
    if [[ -f "${compress_initrd_file}" ]]; then
        sed -i "s|^COMPRESS=.*|COMPRESS=${compress_format}|g" ${compress_initrd_file}
        compress_settings="$(cat ${compress_initrd_file} | grep -E ^COMPRESS=)"
        echo -e "${INFO} Set the [ ${compress_settings} ] in the initramfs.conf file."
    else
        error_msg "The [ ${compress_initrd_file} ] file does not exist."
    fi

    cd /boot
    echo -e "${STEPS} Generating uInitrd file..."

    # Enable update_initramfs
    [[ -f "${initramfs_conf}" ]] && sed -i "s|^update_initramfs=.*|update_initramfs=yes|g" ${initramfs_conf}

    # Generate uInitrd file directly under armbian system
    update-initramfs -c -k ${kernel_outname}

    # Disable update_initramfs
    [[ -f "${initramfs_conf}" ]] && sed -i "s|^update_initramfs=.*|update_initramfs=no|g" ${initramfs_conf}

    if [[ -f "uInitrd" ]]; then
        echo -e "${SUCCESS} The initrd.img and uInitrd files generated successfully."
        [[ ! -L "uInitrd" ]] && mv -vf uInitrd uInitrd-${kernel_outname}
    else
        echo -e "${WARNING} The initrd.img and uInitrd files were not updated."
    fi

    echo -e "${INFO} File situation in the /boot directory after update: \n$(ls -hl *${kernel_outname})"

    # Restore the files in the [ /boot ] directory
    mv -f *${kernel_outname} ${output_path}/boot
    mv -f ${boot_backup_path}/* -t . 2>/dev/null

    # Restore the files in the [ /usr/lib/modules ] directory
    rm -rf /usr/lib/modules/${kernel_outname}
    mv -f ${modules_backup_path}/* -t /usr/lib/modules 2>/dev/null

    # Remove temporary backup directory
    sync && sleep 3
    rm -rf ${boot_backup_path} ${modules_backup_path}
}

packit_dtbs() {
    # Pack 3 dtbs files
    echo -e "${STEPS} Packing the [ ${kernel_outname} ] dtbs packages..."

    cd ${output_path}/dtb/allwinner
    cp -f "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/allwinner"/*.dtb . 2>/dev/null
    [[ "${?}" -eq "0" ]] && {
        [[ -d "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/allwinner/overlay" ]] && {
            mkdir -p overlay
            cp -f "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/allwinner/overlay"/*.dtbo overlay/ 2>/dev/null
        }
        tar -czf "${output_path}/dtb-allwinner-${kernel_outname}.tar.gz" -C "${output_path}/dtb/allwinner" . || error_msg "Failed to create the kernel archive."
        mv -f "${output_path}/dtb-allwinner-${kernel_outname}.tar.gz" ${output_path}/${kernel_version}
        echo -e "${SUCCESS} The [ dtb-allwinner-${kernel_outname}.tar.gz ] file packaged successfully."
    }

    cd ${output_path}/dtb/amlogic
    cp -f "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/amlogic"/*.dtb . 2>/dev/null
    [[ "${?}" -eq "0" ]] && {
        [[ -d "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/amlogic/overlay" ]] && {
            mkdir -p overlay
            cp -f "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/amlogic/overlay"/*.dtbo overlay/ 2>/dev/null
        }
        tar -czf "${output_path}/dtb-amlogic-${kernel_outname}.tar.gz" -C "${output_path}/dtb/amlogic" . || error_msg "Failed to create the kernel archive."
        mv -f "${output_path}/dtb-amlogic-${kernel_outname}.tar.gz" ${output_path}/${kernel_version}
        echo -e "${SUCCESS} The [ dtb-amlogic-${kernel_outname}.tar.gz ] file packaged successfully."
    }

    cd ${output_path}/dtb/rockchip
    cp -f "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/rockchip"/*.dtb . 2>/dev/null
    [[ "${?}" -eq "0" ]] && {
        [[ -d "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/rockchip/overlay" ]] && {
            mkdir -p overlay
            cp -f "${kernel_path}/${local_kernel_path}/arch/${SRC_ARCH}/boot/dts/rockchip/overlay"/*.dtbo overlay/ 2>/dev/null
        }
        tar -czf "${output_path}/dtb-rockchip-${kernel_outname}.tar.gz" -C "${output_path}/dtb/rockchip" . || error_msg "Failed to create the kernel archive."
        mv -f "${output_path}/dtb-rockchip-${kernel_outname}.tar.gz" ${output_path}/${kernel_version}
        echo -e "${SUCCESS} The [ dtb-rockchip-${kernel_outname}.tar.gz ] file packaged successfully."
    }
}

packit_kernel() {
    # Pack 3 kernel files
    echo -e "${STEPS} Packing the [ ${kernel_outname} ] boot, modules and header packages..."

    cd ${output_path}/boot
    rm -rf dtb-*
    chmod +x *
    tar -czf "${output_path}/boot-${kernel_outname}.tar.gz" -C "${output_path}/boot" . || error_msg "Failed to create the kernel archive."
    mv -f "${output_path}/boot-${kernel_outname}.tar.gz" ${output_path}/${kernel_version}
    echo -e "${SUCCESS} The [ boot-${kernel_outname}.tar.gz ] file packaged successfully."

    cd ${output_path}/modules/lib/modules
    tar -czf "${output_path}/modules-${kernel_outname}.tar.gz" -C "${output_path}/modules/lib/modules" . || error_msg "Failed to create the kernel archive."
    mv -f "${output_path}/modules-${kernel_outname}.tar.gz" ${output_path}/${kernel_version}
    echo -e "${SUCCESS} The [ modules-${kernel_outname}.tar.gz ] file packaged successfully."

    cd ${output_path}/header
    tar -czf "${output_path}/header-${kernel_outname}.tar.gz" -C "${output_path}/header" . || error_msg "Failed to create the kernel archive."
    mv -f "${output_path}/header-${kernel_outname}.tar.gz" ${output_path}/${kernel_version}
    echo -e "${SUCCESS} The [ header-${kernel_outname}.tar.gz ] file packaged successfully."
}

create_debs_image() {
    cd ${output_path}

    # 01. Create linux-image deb package (includes boot files and modules)
    echo -e "${STEPS} Creating the [ linux-image ] deb packages..."

    image_pkg="linux-image${custom_name}"
    image_dir="${deb_path}/${image_pkg}"
    mkdir -p ${image_dir}/{DEBIAN,boot,usr/lib/modules}

    # Copy boot files
    cp -af "${output_path}/boot/." "${image_dir}/boot/" || error_msg "Failed to copy boot files into the deb package."
    rm -f ${image_dir}/boot/*.tar.gz 2>/dev/null

    # Copy modules files
    cp -af "${output_path}/modules/lib/modules/${kernel_outname}" "${image_dir}/usr/lib/modules/" || error_msg "Failed to copy modules into the deb package."
    rm -f ${image_dir}/usr/lib/modules/${kernel_outname}/{build,source} 2>/dev/null

    # Generate boot file list for preinst
    boot_file_list="$(cd ${image_dir} && find boot -type f | sort)"

    # Create copyright file
    mkdir -p ${image_dir}/usr/share/doc/${image_pkg}
    cat >${image_dir}/usr/share/doc/${image_pkg}/copyright <<EOF
This is the Linux kernel image, modules and boot files.

The Linux kernel is licensed under the GPL v2 license.
See /usr/share/common-licenses/GPL-2 for the full license text.

Copyright: Linux kernel contributors
Maintainer: ${pkg_maintainer}
EOF

    # Calculate installed size (in KB)
    image_size=$(du -sk ${image_dir} | cut -f1)

    # Create control file for linux-image package
    cat >${image_dir}/DEBIAN/control <<EOF
Package: ${image_pkg}
Version: ${pkg_version}-${pkg_revision}${custom_name}
Architecture: ${pkg_arch}
Maintainer: ${pkg_maintainer}
Installed-Size: ${image_size}
Provides: linux-image
Conflicts: linux-image
Replaces: linux-image
Section: kernel
Priority: optional
Description: Linux kernel image ${kernel_outname}
 Kernel image and modules for ${kernel_outname}
 This package contains vmlinuz, config, System.map, uInitrd and kernel modules.
EOF

    # Create preinst script to remove boot files and modules before install
    cat >${image_dir}/DEBIAN/preinst <<EOF
#!/bin/bash
set -e

# Remove only boot files that will be overwritten by this package
while IFS= read -r f; do
    [[ -n "\${f}" ]] && rm -f "/\${f}" 2>/dev/null || true
done <<'BOOT_LIST'
${boot_file_list}
BOOT_LIST

# Remove old modules files that will be overwritten by this package
for d in /usr/lib/modules/*; do
    if [[ -d "\${d}" ]]; then
        rm -f "\${d}/build" "\${d}/source" 2>/dev/null || true
        rm -f "\${d}"/modules.* 2>/dev/null || true
    fi
done

# Cleaning up beforehand ensures a fresh unpack with no leftover files.
rm -rf /usr/lib/modules/${kernel_outname} 2>/dev/null || true

exit 0
EOF
    chmod 755 ${image_dir}/DEBIAN/preinst

    # Create prerm script to remove modules before uninstall
    cat >${image_dir}/DEBIAN/prerm <<EOF
#!/bin/bash
set -e

# Only clean modules files on remove/purge, NOT during upgrade
case "\${1}" in
    remove|purge)
        rm -rf /usr/lib/modules/${kernel_outname}/modules.* 2>/dev/null || true
        ;;
esac
exit 0
EOF
    chmod 755 ${image_dir}/DEBIAN/prerm

    # Create postrm script to remove modules after uninstall
    cat >${image_dir}/DEBIAN/postrm <<EOF
#!/bin/bash
set -e

# Only remove modules on remove/purge, NOT during upgrade
case "\${1}" in
    remove|purge)
        rm -rf /usr/lib/modules/${kernel_outname} 2>/dev/null || true
        ;;
esac
exit 0
EOF
    chmod 755 ${image_dir}/DEBIAN/postrm

    # Create postinst script for linux-image- package
    cat >${image_dir}/DEBIAN/postinst <<'POSTINST'
#!/bin/bash
set -e

# Read platform info from ophub-release
ophub_release_file="/etc/ophub-release"
if [[ -f "${ophub_release_file}" ]]; then
    source "${ophub_release_file}"
fi

cd /boot

# Handle kernel image based on platform
if [[ -f vmlinuz-KERNEL_NAME ]]; then
    case "${PLATFORM}" in
    amlogic)
        [[ -f zImage ]] && rm -f zImage
        cp -f vmlinuz-KERNEL_NAME zImage
        ;;
    rockchip)
        [[ -f Image ]] && rm -f Image
        ln -sf vmlinuz-KERNEL_NAME Image
        ;;
    allwinner)
        [[ -f Image ]] && rm -f Image
        cp -f vmlinuz-KERNEL_NAME Image
        ;;
    *)
        # Default: Copy to both Image and zImage for compatibility
        [[ -f Image ]] && rm -f Image
        [[ -f zImage ]] && rm -f zImage
        cp -f vmlinuz-KERNEL_NAME Image
        cp -f vmlinuz-KERNEL_NAME zImage
        ;;
    esac
fi

# Run depmod to generate modules.dep and map files
depmod -a KERNEL_NAME 2>/dev/null || true

# Generate initrd.img and uInitrd if not exist
if [[ ! -f /boot/initrd.img-KERNEL_NAME || ! -f /boot/uInitrd-KERNEL_NAME ]]; then
    echo "initrd.img-KERNEL_NAME or uInitrd-KERNEL_NAME not found, generating with update-initramfs..."
    if command -v update-initramfs >/dev/null 2>&1; then
        initramfs_conf="/etc/initramfs-tools/update-initramfs.conf"
        [[ -f "${initramfs_conf}" ]] && sed -i "s|^update_initramfs=.*|update_initramfs=yes|g" "${initramfs_conf}"

        update-initramfs -c -k KERNEL_NAME

        [[ -f "${initramfs_conf}" ]] && sed -i "s|^update_initramfs=.*|update_initramfs=no|g" "${initramfs_conf}"
    else
        echo "WARNING: update-initramfs not found, system may not boot correctly!"
    fi
fi

# Handle uInitrd based on platform and model
if [[ "${MODEL_ID}" =~ ^(r306|r307)$ ]]; then
    # Special handling for MODEL_ID r306 and r307
    [[ -f initrd.img-KERNEL_NAME ]] && {
        [[ -f uInitrd ]] && rm -f uInitrd
        ln -sf initrd.img-KERNEL_NAME uInitrd
    }
elif [[ -f uInitrd-KERNEL_NAME ]]; then
    [[ -f uInitrd ]] && rm -f uInitrd
    case "${PLATFORM}" in
    amlogic|allwinner)
        cp -f uInitrd-KERNEL_NAME uInitrd
        ;;
    rockchip)
        ln -sf uInitrd-KERNEL_NAME uInitrd
        ;;
    *)
        cp -f uInitrd-KERNEL_NAME uInitrd
        ;;
    esac
fi

# Clean up old kernels (keep only the newly installed kernel)
# This matches armbian-update behavior
CURRENT_KERNEL="KERNEL_NAME"

# Clean old boot files (config, initrd.img, System.map, uInitrd, vmlinuz)
for f in /boot/config-* /boot/initrd.img-* /boot/System.map-* /boot/uInitrd-* /boot/vmlinuz-*; do
    [[ -f "${f}" ]] || continue
    [[ "${f}" == *"${CURRENT_KERNEL}"* ]] && continue
    rm -f "${f}" 2>/dev/null || true
done

# Clean old modules directories
for d in /usr/lib/modules/*; do
    [[ -d "${d}" ]] || continue
    [[ "${d}" == *"${CURRENT_KERNEL}"* ]] && continue
    rm -rf "${d}" 2>/dev/null || true
done

# Remove old linux-image packages from dpkg database (background, wait for dpkg lock release)
(
    # Wait for the parent dpkg process to release BOTH the dpkg lock and the apt frontend lock
    while fuser /var/lib/dpkg/lock >/dev/null 2>&1 \
       || fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do sleep 3; done
    for pkg in $(dpkg-query -W -f='${Package}\n' 2>/dev/null | grep -E "^linux-image-"); do
        [[ "${pkg}" == "CURRENT_IMAGE_PKG" ]] && continue
        dpkg --purge --force-depends "${pkg}" 2>/dev/null || true
    done
) &

exit 0
POSTINST
    sed -i "s|KERNEL_NAME|${kernel_outname}|g" ${image_dir}/DEBIAN/postinst
    sed -i "s|CURRENT_IMAGE_PKG|${image_pkg}|g" ${image_dir}/DEBIAN/postinst
    chmod 755 ${image_dir}/DEBIAN/postinst

    # Build the deb package (include version in filename since package name has no version)
    image_deb="linux-image_${pkg_version}-${pkg_revision}${custom_name}_${pkg_arch}.deb"
    dpkg-deb -Zxz --build ${image_dir} ${deb_path}/${image_deb} >/dev/null
    [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} The [ ${image_deb} ] file packaged successfully."
}

create_debs_libc() {
    cd ${output_path}

    # 02. Create linux-libc-dev deb package
    echo -e "${STEPS} Creating the [ linux-libc-dev ] deb packages..."

    libc_pkg="linux-libc-dev${custom_name}"
    libc_dir="${deb_path}/${libc_pkg}"
    mkdir -p ${libc_dir}/{DEBIAN,usr/include}

    # Copy libc headers and organize for aarch64
    cp -af "${output_path}/libc_headers/include/." "${libc_dir}/usr/include/" || error_msg "Failed to copy libc headers into the deb package."

    # Move arch-specific asm headers to aarch64-linux-gnu directory
    if [[ -d "${libc_dir}/usr/include/asm" ]]; then
        mkdir -p ${libc_dir}/usr/include/aarch64-linux-gnu
        mv ${libc_dir}/usr/include/asm ${libc_dir}/usr/include/aarch64-linux-gnu/
    fi

    # Create copyright file
    mkdir -p ${libc_dir}/usr/share/doc/${libc_pkg}
    cat >${libc_dir}/usr/share/doc/${libc_pkg}/copyright <<EOF
This is the Linux kernel headers for libc development.

The Linux kernel is licensed under the GPL v2 license.
See /usr/share/common-licenses/GPL-2 for the full license text.

Copyright: Linux kernel contributors
Maintainer: ${pkg_maintainer}
EOF

    # Calculate installed size
    libc_size=$(du -sk ${libc_dir} | cut -f1)

    # Create control file for linux-libc-dev package
    cat >${libc_dir}/DEBIAN/control <<EOF
Package: ${libc_pkg}
Version: ${pkg_version}-${pkg_revision}${custom_name}
Architecture: ${pkg_arch}
Maintainer: ${pkg_maintainer}
Installed-Size: ${libc_size}
Provides: linux-libc-dev
Conflicts: linux-libc-dev
Replaces: linux-libc-dev
Section: kernel
Priority: optional
Multi-Arch: same
Description: Linux Kernel Headers for development ${kernel_outname}
 This package provides headers from the Linux kernel for use by
 glibc and other userspace libraries and programs.
EOF

    # Create preinst script to remove old linux-libc-dev packages before install
    cat >${libc_dir}/DEBIAN/preinst <<EOF
#!/bin/bash
set -e

exit 0
EOF
    chmod 755 ${libc_dir}/DEBIAN/preinst

    # Create postinst script to clean old linux-libc-dev packages
    cat >${libc_dir}/DEBIAN/postinst <<'POSTINST'
#!/bin/bash
set -e

# Remove old linux-libc-dev packages
(
    # Wait for the parent dpkg process to release BOTH the dpkg lock and the apt frontend lock
    while fuser /var/lib/dpkg/lock >/dev/null 2>&1 \
       || fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do sleep 3; done
    for pkg in $(dpkg-query -W -f='${Package}\n' 2>/dev/null | grep -E '^linux-libc-dev-'); do
        [[ "${pkg}" == "CURRENT_LIBC_PKG" ]] && continue
        dpkg --purge --force-depends "${pkg}" 2>/dev/null || true
    done
) &

exit 0
POSTINST
    sed -i "s|CURRENT_LIBC_PKG|${libc_pkg}|g" ${libc_dir}/DEBIAN/postinst
    chmod 755 ${libc_dir}/DEBIAN/postinst

    # Build the deb package (include version in filename since package name has no version)
    libc_deb="linux-libc-dev_${pkg_version}-${pkg_revision}${custom_name}_${pkg_arch}.deb"
    dpkg-deb -Zxz --build ${libc_dir} ${deb_path}/${libc_deb} >/dev/null
    [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} The [ ${libc_deb} ] file packaged successfully."
}

create_debs_headers() {
    cd ${output_path}

    # 03. Create linux-headers deb package
    echo -e "${STEPS} Creating the [ linux-headers ] deb packages..."

    headers_pkg="linux-headers${custom_name}"
    headers_dir="${deb_path}/${headers_pkg}"
    mkdir -p ${headers_dir}/{DEBIAN,usr/src}

    # Copy header files
    cp -af "${output_path}/header" "${headers_dir}/usr/src/linux-headers-${kernel_outname}" || error_msg "Failed to copy headers into the deb package."

    # Create copyright file
    mkdir -p ${headers_dir}/usr/share/doc/${headers_pkg}
    cat >${headers_dir}/usr/share/doc/${headers_pkg}/copyright <<EOF
This is the Linux kernel headers for building external modules.

The Linux kernel is licensed under the GPL v2 license.
See /usr/share/common-licenses/GPL-2 for the full license text.

Copyright: Linux kernel contributors
Maintainer: ${pkg_maintainer}
EOF

    # Calculate installed size
    headers_size=$(du -sk ${headers_dir} | cut -f1)

    # Create control file for linux-headers package
    {
        cat <<EOF
Package: ${headers_pkg}
Version: ${pkg_version}-${pkg_revision}${custom_name}
Architecture: ${pkg_arch}
Maintainer: ${pkg_maintainer}
Installed-Size: ${headers_size}
Depends: ${image_pkg}
Provides: linux-headers
Conflicts: linux-headers
Replaces: linux-headers
Section: kernel
Priority: optional
Description: Linux kernel headers ${kernel_outname}
 Header files for building modules for Linux kernel ${kernel_outname}
EOF
    } >${headers_dir}/DEBIAN/control

    # Create preinst script to remove old linux-headers files before install
    cat >${headers_dir}/DEBIAN/preinst <<'PREINST'
#!/bin/bash
set -e
exit 0
PREINST
    chmod 755 ${headers_dir}/DEBIAN/preinst

    # Create prerm script to remove build and source symlinks before uninstall
    cat >${headers_dir}/DEBIAN/prerm <<EOF
#!/bin/bash
set -e

# Only remove symlinks on remove/purge, NOT during upgrade
case "\${1}" in
    remove|purge)
        rm -rf /usr/lib/modules/${kernel_outname}/{build,source} 2>/dev/null || true
        ;;
esac
exit 0
EOF
    chmod 755 ${headers_dir}/DEBIAN/prerm

    # Create postrm script to remove header files after uninstall
    cat >${headers_dir}/DEBIAN/postrm <<EOF
#!/bin/bash
set -e

# Only remove headers on remove/purge, NOT during upgrade
case "\${1}" in
    remove|purge)
        rm -rf /usr/src/linux-headers-${kernel_outname} 2>/dev/null || true
        ;;
esac
exit 0
EOF
    chmod 755 ${headers_dir}/DEBIAN/postrm

    # Create postinst script to create build symlink and clean old headers
    cat >${headers_dir}/DEBIAN/postinst <<'POSTINST'
#!/bin/bash
set -e
CURRENT_KERNEL="KERNEL_NAME"

# Ensure build symlink exists in modules directory
if [[ -d /usr/lib/modules/${CURRENT_KERNEL} ]]; then
    cd /usr/lib/modules/${CURRENT_KERNEL}
    [[ -L build ]] || ln -sf /usr/src/linux-headers-${CURRENT_KERNEL} build
fi

# Clean old kernel headers directories
for d in /usr/src/linux-headers-*; do
    [[ -d "${d}" ]] || continue
    [[ "${d}" == *"${CURRENT_KERNEL}"* ]] && continue
    rm -rf "${d}" 2>/dev/null || true
done

# Remove old linux-headers packages from dpkg database (background, wait for dpkg lock release)
(
    # Wait for the parent dpkg process to release BOTH the dpkg lock and the apt frontend lock
    while fuser /var/lib/dpkg/lock >/dev/null 2>&1 \
       || fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do sleep 3; done
    for pkg in $(dpkg-query -W -f='${Package}\n' 2>/dev/null | grep -E "^linux-headers-"); do
        [[ "${pkg}" == "CURRENT_HEADERS_PKG" ]] && continue
        dpkg --purge --force-depends "${pkg}" 2>/dev/null || true
    done
) &

exit 0
POSTINST
    sed -i "s|KERNEL_NAME|${kernel_outname}|g" ${headers_dir}/DEBIAN/postinst
    sed -i "s|CURRENT_HEADERS_PKG|${headers_pkg}|g" ${headers_dir}/DEBIAN/postinst
    chmod 755 ${headers_dir}/DEBIAN/postinst

    headers_deb="linux-headers_${pkg_version}-${pkg_revision}${custom_name}_${pkg_arch}.deb"
    dpkg-deb -Zxz --build ${headers_dir} ${deb_path}/${headers_deb} >/dev/null
    [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} The [ ${headers_deb} ] file packaged successfully."
}

create_debs_dtb() {
    cd ${output_path}

    # 04. Create linux-dtb deb packages for each platform
    echo -e "${STEPS} Creating the [ linux-dtb ] deb packages..."

    declare -A platform_family=(["amlogic"]="meson64" ["rockchip"]="rockchip64" ["allwinner"]="sunxi64")
    platform_list=("amlogic" "rockchip" "allwinner")
    for platform in "${platform_list[@]}"; do
        dtb_source="${output_path}/dtb/${platform}"
        family="${platform_family[${platform}]}"
        # Check if dtb files exist for this platform (at least 30 files)
        dtb_count="$(ls ${dtb_source}/*.dtb 2>/dev/null | wc -l)"
        if [[ "${dtb_count}" -le "30" ]]; then
            echo -e "${INFO} No DTB files for ${family} (${platform}), skipping..."
            continue
        fi

        #echo -e "${INFO} Creating linux-dtb-${family} deb package..."
        dtb_pkg="linux-dtb-${family}${custom_name}"
        dtb_dir="${deb_path}/${dtb_pkg}"
        mkdir -p ${dtb_dir}/{DEBIAN,boot/dtb/${platform}}

        # Copy dtb files
        cp -af "${dtb_source}/." "${dtb_dir}/boot/dtb/${platform}/" || error_msg "Failed to copy DTB files into the deb package."

        # Create copyright file
        mkdir -p ${dtb_dir}/usr/share/doc/${dtb_pkg}
        cat >${dtb_dir}/usr/share/doc/${dtb_pkg}/copyright <<EOF
This is the Linux kernel device tree blob files for ${family} (${platform}) platform.

The Linux kernel is licensed under the GPL v2 license.
See /usr/share/common-licenses/GPL-2 for the full license text.

Copyright: Linux kernel contributors
Maintainer: ${pkg_maintainer}
EOF

        # Calculate installed size
        dtb_size=$(du -sk ${dtb_dir} | cut -f1)

        # Create control file for linux-dtb package
        cat >${dtb_dir}/DEBIAN/control <<EOF
Package: ${dtb_pkg}
Version: ${pkg_version}-${pkg_revision}${custom_name}
Architecture: ${pkg_arch}
Maintainer: ${pkg_maintainer}
Installed-Size: ${dtb_size}
Depends: ${image_pkg}
Provides: linux-dtb-${family}
Conflicts: linux-dtb-${family}
Replaces: linux-dtb-${family}
Section: kernel
Priority: optional
Description: Linux kernel DTB files for ${family} ${kernel_outname}
 Device tree blob files for ${family} (${platform}) platform
EOF

        # Create preinst script to remove dtb files before installation
        cat >${dtb_dir}/DEBIAN/preinst <<EOF
#!/bin/bash
set -e

# Remove only files that will be overwritten by this package
rm -rf /boot/dtb/* 2>/dev/null || true

exit 0
EOF
        chmod 755 ${dtb_dir}/DEBIAN/preinst

        # Create postinst script to manage dtb symlinks and clean old packages
        cat >${dtb_dir}/DEBIAN/postinst <<EOF
#!/bin/bash
set -e

CURRENT_KERNEL="KERNEL_NAME"

# Clean old dtb symlinks (e.g., /boot/dtb-xxx)
for l in /boot/dtb-*; do
    [[ -L "\${l}" || -d "\${l}" ]] || continue
    [[ "\${l}" == *"\${CURRENT_KERNEL}"* ]] && continue
    rm -rf "\${l}" 2>/dev/null || true
done

# Platform-specific handling for rockchip
if [[ "DTB_FAMILY" == "rockchip64" || "DTB_PLATFORM" == "rockchip" ]]; then
    # Create dtb symlink for rockchip platform (matches armbian-update behavior)
    cd /boot
    [[ -d dtb ]] && ln -sfn dtb dtb-\${CURRENT_KERNEL}
fi

exit 0
EOF
        sed -i "s|KERNEL_NAME|${kernel_outname}|g" ${dtb_dir}/DEBIAN/postinst
        sed -i "s|DTB_FAMILY|${family}|g" ${dtb_dir}/DEBIAN/postinst
        sed -i "s|DTB_PLATFORM|${platform}|g" ${dtb_dir}/DEBIAN/postinst
        chmod 755 ${dtb_dir}/DEBIAN/postinst

        # Build the deb package
        dtb_deb="linux-dtb-${family}_${pkg_version}-${pkg_revision}${custom_name}_${pkg_arch}.deb"
        dpkg-deb -Zxz --build ${dtb_dir} ${deb_path}/${dtb_deb} >/dev/null
        [[ "${?}" -eq "0" ]] && echo -e "${SUCCESS} The [ ${dtb_deb} ] file packaged successfully."
    done
}

create_debs() {
    cd ${output_path}

    # Create deb packages for kernel installation
    echo -e "${STEPS} Creating all deb packages..."

    # Create all deb packages
    create_debs_image
    create_debs_libc
    create_debs_headers
    create_debs_dtb
}

compile_selection() {
    # Compile by selection
    if [[ "${package_list}" == "dtbs" ]]; then
        compile_dtbs
        packit_dtbs
    else
        compile_kernel
        generate_uinitrd
        packit_dtbs
        packit_kernel
        create_debs
    fi

    cd ${output_path}/${kernel_version}
    # Add sha256sum integrity verification file
    sha256sum *.tar.gz >sha256sums 2>/dev/null || true

    cd ${output_path}/deb-${kernel_version} || return 1
    # Cleanup temporary build directories, keep only .deb files
    find . -mindepth 1 -maxdepth 1 -type d -exec rm -rf {} +
    # Add sha256sum integrity verification file
    sha256sum *.deb >sha256sums 2>/dev/null || true

    cd ${output_path}

    # Rename kernel version directory and deb package directory if the code branch is different from the repo branch
    if [[ "${generate_name_suffix}" =~ ^(true|yes)$ ]]; then
        # Rename kernel version directory
        rm -rf ${kernel_version}${custom_name}
        mv -f ${kernel_version} ${kernel_version}${custom_name}
        echo -e "${INFO} Renamed kernel version directory to [ ${kernel_version}${custom_name} ]"

        # Rename deb package directory
        rm -rf deb-${kernel_version}${custom_name}
        mv -f deb-${kernel_version} deb-${kernel_version}${custom_name}
        echo -e "${INFO} Renamed deb package directory to [ deb-${kernel_version}${custom_name} ]"

        # Update kernel_version variable to include the code branch for packaging
        kernel_version="${kernel_version}${custom_name}"
    fi

    # Package all kernel tar files into a single tar.gz file
    tar -czf "${kernel_version}.tar.gz" "${kernel_version}" || error_msg "Failed to create the final kernel archive."
    echo -e "${SUCCESS} All kernel tar packages packaged successfully."
    # Package all kernel deb files into a single tar.gz file
    tar -czf "deb-${kernel_version}.tar.gz" "deb-${kernel_version}" || error_msg "Failed to create the final kernel archive."
    echo -e "${SUCCESS} All kernel deb packages packaged successfully."

    echo -e "${INFO} Kernel series files are stored in [ ${output_path} ]."
    echo -e "${INFO} Current space usage: \n$(df -hT ${output_path}) \n"
}

clean_tmp() {
    cd ${current_path}
    echo -e "${STEPS} Cleaning up temporary files..."

    sync && sleep 3
    rm -rf ${output_path}/{boot/,dtb/,modules/,header/,libc_headers/,${kernel_version}/,deb-${kernel_version}/} || true
    [[ "${delete_source}" =~ ^(true|yes)$ ]] && rm -rf ${kernel_path}/* || true
    rm -rf ${tmp_backup_path} || true

    # Show ccache statistics
    echo -e "${INFO} ccache statistics:"
    ccache -s 2>/dev/null

    echo -e "${SUCCESS} Cleanup completed successfully."
}

loop_recompile() {
    cd ${current_path}

    j="1"
    for k in ${build_kernel[@]}; do
        # kernel_version, such as [ 6.1.15 ]
        kernel_version="${k}"
        # kernel <VERSION> and <PATCHLEVEL>, such as [ 6.1 ]
        kernel_verpatch="$(echo ${kernel_version} | awk -F '.' '{print $1"."$2}')"
        # kernel <SUBLEVEL>, such as [ 15 ]
        kernel_sub="$(echo ${kernel_version} | awk -F '.' '{print $3}')"

        # The loop variable assignment
        if [[ -z "${code_repo}" ]]; then
            server_kernel_repo="${code_owner}/linux-${kernel_verpatch}.y"
            local_kernel_path="linux-${kernel_verpatch}.y"
        else
            server_kernel_repo="${code_owner}/${code_repo}"
            local_kernel_path="${code_repo}-${code_branch}"
        fi

        # Show compilation start information
        echo -e "${INFO} Armbian space usage before compilation: \n$(df -hT ${kernel_path}) \n"
        echo -e "${INFO} Armbian memory before compilation: \n$(free -h) \n"

        # Check disk space size
        echo -ne "(${j}) Compiling kernel [\033[92m ${kernel_version} \033[0m]. "
        now_remaining_space="$(df -PTk ${kernel_path} | tail -n1 | awk '{printf "%d", $5/1024/1024}')"
        [[ -z "${now_remaining_space}" ]] && now_remaining_space="0"
        if [[ "${now_remaining_space}" -le "15" ]]; then
            echo -e "${WARNING} Remaining space is less than 15G, exiting compilation."
            break
        else
            echo "Remaining space is ${now_remaining_space}G."
        fi

        # Execute the following functions in sequence
        get_kernel_source
        get_kernel_config
        compile_env
        compile_selection
        clean_tmp

        ((j++))
    done
}

# Show welcome message
echo -e "${STEPS} Starting kernel compilation with Armbian..."
echo -e "${INFO} The Armbian environment: [ ${host_release} / ${arch_info} ]"

# Check script permission, supports running on Armbian system.
[[ "$(id -u)" == "0" ]] || error_msg "Please run this script as root: [ sudo ./${0} ]"
[[ "${arch_info}" == "aarch64" ]] || error_msg "The script only supports running under Armbian system."

# Initialize variables
init_var "${@}"
# Output log to file
[[ "${enable_log}" =~ ^(true|yes)$ ]] && log_to_file
# Check and install the toolchain
toolchain_check
# Query the latest kernel version
[[ "${auto_kernel}" =~ ^(true|yes)$ ]] && query_version

# Show compile settings
echo -e "${INFO} Kernel compilation toolchain: [ ${toolchain_name} ]"
echo -e "${INFO} Kernel source: [ ${code_owner} ]"
echo -e "${INFO} Kernel repo: [ ${linux_repo} ]"
echo -e "${INFO} Kernel branch: [ ${code_branch} ]"
echo -e "${INFO} Kernel patch: [ ${auto_patch} ]"
echo -e "${INFO} Kernel arch: [ ${SRC_ARCH} ]"
echo -e "${INFO} Kernel package: [ ${package_list} ]"
echo -e "${INFO} Kernel signature: [ ${custom_name} ]"
echo -e "${INFO} Latest kernel version: [ ${auto_kernel} ]"
echo -e "${INFO} Kernel initrd compress: [ ${compress_format} ]"
echo -e "${INFO} Ccache clear: [ ${ccache_clear} ]"
echo -e "${INFO} Delete source: [ ${delete_source} ]"
echo -e "${INFO} Silent log: [ ${silent_log} ]"
echo -e "${INFO} Kernel list: [ $(echo ${build_kernel[@]} | xargs) ] \n"

# Loop to compile the kernel
loop_recompile

# Show compilation end information
echo -e "${STEPS} Armbian space usage after compilation: \n$(df -hT ${kernel_path}) \n"
echo -e "${SUCCESS} Kernel compilation completed successfully."
