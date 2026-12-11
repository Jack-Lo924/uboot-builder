#!/bin/bash
#################################################################################
# Copyright 2026 Technexion Ltd.
#
# Author: Jack Lo <jack.lo@technexion.com>
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License version 2 as
# published by the Free Software Foundation.
#################################################################################
script_path=$(readlink -f "${BASH_SOURCE[0]}")
script_dir=$(dirname "$script_path")
script_name=$(basename "$script_path")
. ${script_dir}/func.sh

export CROSS_COMPILE=aarch64-none-linux-gnu-
export ARCH=arm64
export TOOLS=/opt/toolchains
DEBUG_MODE="yes"
PROJECT="edm-imx95"

declare -A deviceParam=(
  ["edm-imx95"]="ddr=lpddr5_multi,      platform=imx95cpu19_b0, dtbs=imx95-edm-evm.dtb, uboot_conf=edm-imx95_defconfig, sm_conf=edm-imx95"
  ["edm-imx95-r"]="ddr=lpddr4x_multi,   platform=imx95cpu19_b0, dtbs=imx95-edm-evm.dtb, uboot_conf=edm-imx95_defconfig, sm_conf=edm-imx95"
  ["mesos-v1300"]="ddr=lpddr5_multi,    platform=imx95cpu15_b0, dtbs=imx95-mesos.dtb, uboot_conf=edm-imx95_defconfig, sm_conf=mesos-imx95"
  ["mesos-v1300-r"]="ddr=lpddr4x_multi, platform=imx95cpu19_b0, dtbs=imx95-mesos.dtb, uboot_conf=edm-imx95_defconfig, sm_conf=mesos-imx95"
)

declare -A platformParam=(
  ["imx95cpu19_b0"]="base=imx95, rev=B0, boot_seek=32, atf_base=0x30890000, target=iMX95, soc_dir=iMX95, ddr_fw=imx95"
  ["imx95cpu15_b0"]="base=imx95, rev=B0, boot_seek=32, atf_base=0x30890000, target=iMX95, soc_dir=iMX95, ddr_fw=imx95"
)

declare -A ddrFwVerParam=(
    ["imx95"]="ddr_fw_ver=8.32-1991416, ele_fw_ver=2.0.6-c0b284c, ver_str=v202409"
)

install_firmware() {
    local fw_dir_base="$(dir ddr_fw)"
    mkdir -p ${fw_dir_base}
    pushd ${fw_dir_base}
        local fw_name="firmware-imx-$(get_ddr_fw_ver)"
        download_firmware "${fw_name}"

        local src_base_dir="${fw_name}/firmware/ddr/synopsys"
        local ddr_name=$(get_ddr_name)
        local ddr_ver_str=$(get_ddr_ver_str)

        copy_to ${src_base_dir}/${ddr_name}_dmem_qb_${ddr_ver_str}.bin  mkimg_soc
        copy_to ${src_base_dir}/${ddr_name}_dmem_${ddr_ver_str}.bin     mkimg_soc
        copy_to ${src_base_dir}/${ddr_name}_imem_qb_${ddr_ver_str}.bin  mkimg_soc
        copy_to ${src_base_dir}/${ddr_name}_imem_${ddr_ver_str}.bin     mkimg_soc

        local soc_lower=$(echo $(get_soc_dir) | sed 's/^i//' | tr '[:upper:]' '[:lower:]')

        local rev_lower=$(echo "$(get_rev)" | tr '[:upper:]' '[:lower:]')
        local ahab_img="${soc_lower}${rev_lower}-ahab-container.img"
        download_firmware "firmware-ele-imx-$(get_ele_fw_ver)"
        copy_to "firmware-ele-imx-$(get_ele_fw_ver)/${ahab_img}" mkimg_soc
    popd
}


install_uboot_dtb() {
    pushd $(dir uboot)
    copy_to ./build/u-boot.bin          mkimg_soc
    copy_to ./build/spl/u-boot-spl.bin  mkimg_soc

    #Copy device tree file
    local dts_files="$(get_dtbs)"
    for DTB in ${dts_files}
    do
        copy_to ./build/arch/arm/dts/$(get_dtbs) mkimg_soc
    done
    popd
}

build_flash_bin() {
    local target_name=$1
    local target_type=$2
    pushd $(dir mkimg)
        copy_to $(dir uboot)/build/tools/mkimage mkimg_soc mkimage_uboot
        run_cmd "Generate boot:$(dir mkimg_soc) image" "yes" \
            "make -j$(nproc) SOC=$(get_soc_target) REV=$(get_rev) OEI=\"YES\" LPDDR_TYPE=$(get_ddr_name) dtbs=$(get_dtbs) ${target_type}"
        copy_to $(dir mkimg_soc)/flash.bin output "${target_name}_flash.bin"
    popd
}

set_project() {
    local project_name=$1

    export PROJECT="$project_name"
    info_msg "Set project:$PROJECT"
}

build_oei() {
    info_msg "Build OEI image.."
    pushd $(dir oei)
    local ddr_conf=$(get_ddr_type)
    if [ "${ddr_conf}" == "" ]; then
        error_msg "Not support DDR type:${ddr_conf}"
    fi

    local board_name="edm-imx95"
    run_cached_make "Build imx-oei-ddr" oei "-j$(nproc)" \
        "board=$board_name" oei=ddr "r=$(get_rev)" "DDR_CONFIG=$ddr_conf" DEBUG=1
    run_cached_make "Build imx-oei-tcm" oei "-j$(nproc)" \
            "board=$board_name" oei=tcm "r=$(get_rev)" DEBUG=1
    copy_to "build/${board_name}/ddr/oei-m33-ddr.bin" mkimg_soc
    popd
}

build_sm() {
    info_msg "Build SM image.."
    pushd $(dir sm)
        local cfg_name="edm-imx95"
        run_cmd "Build imx-sm" "yes" "make -j$(nproc) config=$(get_sm_conf) clean"
        if [ ! -d "$(dir sm)/configs/$(get_sm_conf)" ]; then
            run_cmd "Build imx-sm" "yes" "make -j$(nproc) config=$(get_sm_conf) cfg"
        fi
        run_cached_make "Build imx-sm" sm "-j$(nproc)" "config=$(get_sm_conf)" all
        copy_to "build/${cfg_name}/m33_image.bin" mkimg_soc
    popd
}

build_atf() {
    info_msg "Build ATF image.."
    pushd $(dir atf)
        run_cmd "Delete bl31.bin" "no" "find -name bl31.bin -delete"
        run_cached_make "Build imx-atf" atf "-j$(nproc)" \
            "PLAT=$(get_platform_base)" "IMX_BOOT_UART_BASE=$(get_atf_base)" bl31
        mkdir -p "$(dir uboot)/build/"
        copy_file "build/imx95/release/bl31.bin" "$(dir uboot)/build/"
        copy_to "build/imx95/release/bl31.bin" mkimg_soc
    popd
}

build_uboot() {
    info_msg "Build UBOOT image.."
    pushd $(dir uboot)
        SOC=imx95
        run_cmd "Build imx-boot ${SOC} config" "yes" "make O=./build $(get_uboot_conf)"
        run_cached_make "Build imx-boot ${SOC}" uboot O=./build "-j$(nproc)"
    popd
}

build_all() {
    build_oei
    build_sm
    build_atf
    build_uboot
    install_uboot_dtb
    install_firmware
    build_flash_bin  $(to_file_name ${PROJECT}) "flash_a55"

    info_msg "Finish build UBOOT!!!"
}

show_help() {
    cat << EOF
Usage: $0 [OPTIONS]

Options:
  -h, --help                     Show this help message and exit.
  -c, --clean                    Clean previous build artifacts and exit.
  -p, --set-project-type <TYPE>  Specify the build project type (edm-imx95 or edm-imx95-r).
  -b, --build                    Start the build process.

Examples:
  $0 -c
  $0 -p edm-imx95 -b
  $0 --set-project-type edm-imx95-r --build
EOF
}

output_clean() {
    run_cmd "Clean output file" false \
        "rm -rf $(dir atf)/build/ $(dir oei)/build/ $(dir sm)/build/ $(dir uboot)/build/"
    info_msg "Finish clean output files!!!"
}

PARSED_OPTIONS=$(getopt -o hbcp:s --long help,build,clean,set-project-type:,shell --name "$0" -- "$@")

if [ $? -ne 0 ]; then
    echo "farser fail！" >&2
    show_help
    exit 1
fi
if [ "$#" -eq 0 ]; then
    echo "Error: No options provided." >&2
    show_help
    exit 1
fi
DO_CLEAN=false
DO_BUILD=false

mkdir -p $(dir output)

eval "set -- $PARSED_OPTIONS"
while true; do
    case "$1" in
        # TODO:remote
        -s|--shell)
        /bin/bash
        shift 1
        ;;
        -h|--help)
            show_help
            shift
            exit 0
            ;;
        -b|--build)
            DO_BUILD=true
            shift 1
            ;;
        -c|--clean)
            DO_CLEAN=true
            shift 1
            ;;
        -p|--set-project-type)
            set_project $2
            shift 2
            ;;

        --) shift
            break
            ;;
        *) error_msg "parser error" >&2
            exit 1
            ;;
    esac
done

if [ "$DO_CLEAN" = true ]; then
    output_clean
fi

if [ "$DO_BUILD" = true ]; then
    if [ -z "$PROJECT" ]; then
        echo "Error: Project type is required for building. Use -p <edm-imx95|edm-imx95-r>." >&2
        exit 1
    fi
    echo "Starting build for $PROJECT..."
    build_all
fi
