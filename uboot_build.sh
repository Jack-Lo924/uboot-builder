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
echo "script_path:${script_path}"
cwd=$(pwd)
docker_run() {
    local cache_dir=${cwd}/.ccache
    mkdir -p ${cache_dir}
    local cmd="docker run -it --rm -v "$cache_dir:/ccache" -e CCACHE_DIR=/ccache -v ${cwd}:/workspace tn_uboot_builder:v1 $@"
    info_msg "Docker cmd:$cmd"
    run_cmd "Start docker" "yes" "${cmd}"
}

if [ "$cwd" != "/workspace" ]; then
    . ${script_dir}/script/func.sh
    docker_run $@
else
    ls
    ls $script_dir/script/
    /workspace/tools/script/uboot_tool.sh $@
fi
