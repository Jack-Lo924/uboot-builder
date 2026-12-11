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

info_msg() {
  echo "[INFO][${FUNCNAME[1]}] $1"
}
error_msg() {
  echo "[ERROR][${FUNCNAME[1]}] $1"
  exit -1
}
warning_msg() {
  echo "[WARN][${FUNCNAME[1]}] $1"
}
debug_msg() {
    if [ "$DEBUG_MODE" == "yes" ]; then
    echo "[DBG][${FUNCNAME[1]}] $1"
    fi
}

error_check() {
    local ret=$1
    local msg=$2
    if [ "$ret" != "0" ]; then
        error_msg "${msg} FAIL!!!"
    fi
}

run_cmd() {
    local label=$1
    local err_exit=$2
    local cmd_str=$3

    info_msg "${label}, Running command: $cmd_str"
    eval "$cmd_str"
    local ret=$?
    if [ "$ret" == "0" ]; then
        return 0
    fi

    if [ "$ret" == "0" ]; then
        return 0
    fi

    if [ "$err_exit" == "yes" ]; then
        error_msg "[$label] Command failed: $cmd_str"
    else
        warning_msg "[$label] Command failed: $cmd_str"
    fi
}

run_cached_make() {
    local label=$1 component=$2
    shift 2

    local -a compiler_args=()
    if [ -z "${CCACHE_DISABLE:-}" ] && command -v ccache >/dev/null 2>&1; then
        case "$component" in
            oei) compiler_args+=('CC=ccache $(OEI_CROSS_COMPILE)$(cc)') ;;
            sm) compiler_args+=('CC=ccache $(SM_CROSS_COMPILE)$(cc)') ;;
            atf) compiler_args+=('CC=ccache $(CROSS_COMPILE)gcc') ;;
            uboot)
                compiler_args+=('CC=ccache $(CROSS_COMPILE)gcc'
                                'HOSTCC=ccache cc' 'HOSTCXX=ccache c++')
                ;;
        esac
    fi

    info_msg "$label"
    make "${compiler_args[@]}" "$@" || error_msg "[$label] Build failed"
}

copy_file() {
    local src=$1
    local dest=$2
    info_msg "Copy file $src to $dest ..."
    cp $src $dest
    if [ "$?" != "0" ]; then
        error_msg "Fails to copy ${src} to ${dest}"
    fi
    echo " success"
}



get_param_value() {
  local key=$1
  local params=$2

  IFS=',' read -ra pairs <<< "$params"

  for pair in "${pairs[@]}"; do
      pair=$(echo "$pair" | xargs)

      echo "$pair" | grep -q "$key="
      if [[ "$?" != "0" ]]; then
          continue
      fi

      local value="${pair#*=}"
      echo "$value"
      return
  done
}

get_value() {
    local type="$1"
    local key="$2"
    local valKey="$3"

    valStr=""

    case $type in
        device)   valStr=${deviceParam[$key]}       ;;
        platform) valStr="${platformParam[${key}]}" ;;
        ddr_fw)   valStr="${ddrFwVerParam[${key}]}" ;;
    esac
    local dataVal=$(get_param_value "$valKey" "${valStr}")
    echo "$dataVal"
}


download_firmware() {
    local fw_name=$1
    if [ ! -d ${fw_name} ] ; then
        run_cmd "Download DDR firmware" "yes" "wget https://www.nxp.com/lgfiles/NMG/MAD/YOCTO/${fw_name}.bin"
        run_cmd "Change mode" "yes" "chmod +x ${fw_name}.bin"
        run_cmd "Install run" "yes" "./${fw_name}.bin"
    fi
}

get_file_type() {
    local file_path=$1
    local file_type=$2
    local EXT="${file_path##*.}"
    local EXT_LOWER="${EXT,,}"
    echo "${EXT_LOWER}"
}

is_file_type() {
    local file_path=$1
    local file_type=$2

    if [[ "$(get_file_type "${file_path}")" == "$file_type" ]]; then
        echo "0"
    else
        echo "1"
    fi
}

dir() {
    local dir_type=$1
    local arg_opt=$2

    local base_dir="/workspace"
    local src_dir="$base_dir/sources"

    case $dir_type in
        src)       echo "${src_dir}"                        ;;
        ddr_fw)    echo "$base_dir/ddr_fw"                  ;;
        mkimg)     echo "${src_dir}/imx-mkimage"            ;;
        mkimg_soc) echo "${src_dir}/imx-mkimage/$(get_soc_dir)" ;;
        uboot)     echo "${src_dir}/u-boot-tn-imx"          ;;
        oei)       echo "${src_dir}/imx-oei"                ;;
        sm)        echo "${src_dir}/imx-sm"                 ;;
        atf)       echo "${src_dir}/imx-atf"                ;;
        output)    echo "${base_dir}/output"                ;;
    esac
}

copy_to() {
    local src=$1
    local dir_type=$2
    local new_name=$3
    if [ "${new_name}" == "" ]; then
        copy_file ${src} $(dir ${dir_type})/
    else
        copy_file ${src} $(dir ${dir_type})/${new_name}
    fi
}

to_file_name() {
    local str=$1
    echo "${str//-/_}"
}

get_ddr_type() {
    echo "$(get_value device ${PROJECT} ddr)"
}

is_ddr4() {
    case $(get_ddr_type) in
        "lpddr4x"*) echo "1";;
        *) echo "0" ;;
    esac
}

get_ddr_name() {
    local ddr_name="lpddr5"
    if [ "$(is_ddr4)" == "1" ]; then
        ddr_name="lpddr4x"
    fi
    echo "${ddr_name}"
}

get_platform() {
    local val=$(get_value "device" "${PROJECT}" "platform")
    echo "$val"
}

get_platform_base() {
    echo "$(get_value platform $(get_platform) base)"
}

get_rev() {
    echo "$(get_value platform $(get_platform) rev)"
}

get_atf_base() {
    echo "$(get_value platform $(get_platform) atf_base)"
}


get_sm_conf() {
    echo "$(get_value "device" "${PROJECT}" "sm_conf")"
}

get_uboot_conf() {
    echo "$(get_value "device" "${PROJECT}" "uboot_conf")"
}

get_dtbs() {
    echo "$(get_value "device" "${PROJECT}" "dtbs")"
}

get_soc_dir() {
    echo "$(get_value platform $(get_platform) soc_dir)"
}

get_soc_target() {
    echo "$(get_value platform $(get_platform) target)"
}

get_ddr_fw_name() {
    echo "$(get_value platform $(get_platform) ddr_fw)"
}

get_ddr_fw_ver() {
    echo "$(get_value ddr_fw $(get_ddr_fw_name) ddr_fw_ver)"
}

get_ele_fw_ver() {
    echo "$(get_value ddr_fw $(get_ddr_fw_name) ele_fw_ver)"
}

get_ddr_ver_str() {
    echo "$(get_value ddr_fw $(get_ddr_fw_name) ver_str)"
}
