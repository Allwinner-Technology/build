#!/bin/bash
# Copyright (c) 2019-2025 Allwinner Technology Co., Ltd. ALL rights reserved.
#
# V821 series chip-model / debug-baud selection for the open SDK.
#
# Ported from tina-v821:
#   openwrt/target/v821/v821-common/v821_select_lunch_hook.sh
# but without the openwrt/lunch dependency: the result is persisted to
# ${LICHEE_TOP_DIR}/.buildconfig_chip and applied through tools/quick/quick_config.
#
# Entry points:
#   v821_lunch_config      - always ask (used by `./build.sh config`)
#   v821_lunch_if_needed   - ask only when .buildconfig_chip does not exist yet

# chip silk-screen models, kept in sync with tina's
# openwrt/target/v821/v821-common/v821_select_lunch_hook.sh
V821_SUB_MODELS="L2-XXX M2-WXX L2-WXX L2-BXX M2-WBX L2-WBX D2-WBX M2-WB2 L2-WB2 BL2-XXX BM2-WXX BL2-WXX BD2-WXX LX-WB2 MX-WBX MX-WB2"
V521_SUB_MODELS="D2-WXX D2-WBX BD2-WXX"
V821_MAIN_MODELS="V821 V521"

v821_lunch_topdir()
{
	if [ -n "${LICHEE_TOP_DIR}" ] && [ -d "${LICHEE_TOP_DIR}" ]; then
		echo "${LICHEE_TOP_DIR}"
	else
		(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
	fi
}

v821_chip_config_file()
{
	echo "$(v821_lunch_topdir)/.buildconfig_chip"
}

function v821_read_config_value()
{
	local key="$1"
	local file
	local value=""

	file=$(v821_chip_config_file)
	if [ -f "$file" ]; then
		value=$(grep -E "^${key}:=" "$file" | cut -d'=' -f2)
	fi

	echo "$value"
}

function v821_write_config_value()
{
	local key="$1"
	local value="$2"
	local file

	file=$(v821_chip_config_file)
	if [ ! -f "$file" ]; then
		touch "$file"
	fi

	if grep -qE "^${key}:=" "$file"; then
		sed -i "s/^${key}:=.*/${key}:=${value}/" "$file"
	else
		echo "${key}:=${value}" >> "$file"
	fi
}

# Map a 1-based index or a literal value onto one entry of the list.
# echo the resolved value, or nothing when the input is invalid.
function v821_menu_resolve()
{
	local input="$1"
	shift
	local options=("$@")
	local cnt=${#options[@]}

	if [ -z "${input}" ]; then
		return 1
	fi

	if [[ "${input}" =~ ^[0-9]+$ ]] && ((input >= 1 && input <= cnt)); then
		echo "${options[$((input - 1))]}"
		return 0
	fi

	local opt
	for opt in "${options[@]}"; do
		if [ "X${opt}" = "X${input}" ]; then
			echo "${opt}"
			return 0
		fi
	done

	return 1
}

# The open SDK only supports the B revision; models whose name has no `B`
# (L2-XXX / M2-WXX / L2-WXX / D2-WXX ...) must not be selectable.
function v821_model_allowed()
{
	case "$1" in
		*B*) return 0 ;;
		*) return 1 ;;
	esac
}

function v821_filter_models()
{
	local model

	for model in "$@"; do
		v821_model_allowed "${model}" && echo "${model}"
	done
}

# All chip silk-screen models as one flat list: V821<sub> then V521<sub>.
function v821_list_chip_models()
{
	local sub

	for sub in $(v821_sub_models_for V821); do
		echo "V821${sub}"
	done
	for sub in $(v821_sub_models_for V521); do
		echo "V521${sub}"
	done
}

function v821_default_chip_model()
{
	echo "V821L2-WBX"
}

# Split a full model (e.g. V821L2-WBX) into family + sub-model.
function v821_main_of_model()
{
	local model="$1"

	case "${model}" in
		V821*) echo "V821" ;;
		V521*) echo "V521" ;;
		*) return 1 ;;
	esac
}

function v821_sub_of_model()
{
	local model="$1"
	local main

	main=$(v821_main_of_model "${model}") || return 1
	echo "${model#${main}}"
}

function v821_sub_models_for()
{
	case "$1" in
		V821) v821_filter_models ${V821_SUB_MODELS} ;;
		V521) v821_filter_models ${V521_SUB_MODELS} ;;
		*) return 1 ;;
	esac
}

# The chip model is picked from the `ic` menu of `./build.sh config` in two
# steps: family (V821/V521) first, then the sub-model.  LICHEE_IC stays
# "v821"; the full model is persisted in .buildconfig_chip and applied through
# quick_config once the configuration is finished.
function v821_select_ic_model()
{
	local current
	local main
	local main_idx=-1
	local i
	local choice
	local resolved

	current=$(v821_read_config_value "SELECT_CHIP_VER")
	current=${current:-$(v821_default_chip_model)}

	local mains=(${V821_MAIN_MODELS})
	main=$(v821_main_of_model "${current}")
	main=${main:-V821}

	for i in "${!mains[@]}"; do
		if [ "X${mains[$i]}" = "X${main}" ]; then
			main_idx=$i
			break
		fi
	done
	[ ${main_idx} -lt 0 ] && main_idx=0

	echo "Select ic family:"
	for i in "${!mains[@]}"; do
		printf "%4d. %s\n" $((i + 1)) "${mains[$i]}"
	done

	while true; do
		choice=""
		read -p "Choice [${mains[$main_idx]}]: " choice
		[ -z "${choice}" ] && choice=$((main_idx + 1))
		resolved=$(v821_menu_resolve "${choice}" "${mains[@]}")
		if [ -n "${resolved}" ]; then
			main="${resolved}"
			break
		fi
		printf "Invalid input ...\n"
	done

	local subs=($(v821_sub_models_for "${main}"))
	local sub_idx=-1
	local current_sub=""

	if [ "${#subs[@]}" -eq 0 ]; then
		echo "ERROR: no sub models for ${main}"
		return 1
	fi

	if [ "X$(v821_main_of_model "${current}")" = "X${main}" ]; then
		current_sub=$(v821_sub_of_model "${current}")
	fi
	for i in "${!subs[@]}"; do
		if [ "X${subs[$i]}" = "X${current_sub}" ]; then
			sub_idx=$i
			break
		fi
	done
	[ ${sub_idx} -lt 0 ] && sub_idx=0

	echo
	echo "Select ${main} model:"
	for i in "${!subs[@]}"; do
		printf "%4d. %s\n" $((i + 1)) "${subs[$i]}"
	done

	while true; do
		choice=""
		read -p "Choice [${subs[$sub_idx]}]: " choice
		[ -z "${choice}" ] && choice=$((sub_idx + 1))
		# accept the sub-model (L2-WBX) or the full model (V821L2-WBX)
		if [ "${choice#${main}}" != "${choice}" ]; then
			choice="${choice#${main}}"
		fi
		resolved=$(v821_menu_resolve "${choice}" "${subs[@]}")
		if [ -n "${resolved}" ]; then
			current_sub="${resolved}"
			break
		fi
		printf "Invalid input ...\n"
	done

	local full="${main}${current_sub}"
	v821_write_config_value "SELECT_CHIP_VER" "${full}"
	export LICHEE_IC=v821
	save_config "LICHEE_IC" "v821" "$BUILD_CONFIG"
	echo "Select chip model: ${full}"
	return 0
}

function v821_select_baud_rate()
{
	local baud_rate
	local last_selected_baud_rate
	local baud_rate_options=("115200" "1500000")

	last_selected_baud_rate=$(v821_read_config_value "SELECT_BAUD_RATE")
	last_selected_baud_rate=${last_selected_baud_rate:-115200}

	echo "Select debug uart baud rate:"
	local i
	for i in "${!baud_rate_options[@]}"; do
		echo "    $((i + 1)). ${baud_rate_options[$i]}"
	done
	echo -n "Which baud rate would you like? [${last_selected_baud_rate}]: "
	baud_rate=""
	read baud_rate
	baud_rate=${baud_rate:-${last_selected_baud_rate}}

	baud_rate=$(v821_menu_resolve "${baud_rate}" "${baud_rate_options[@]}")
	if [ -z "${baud_rate}" ]; then
		echo "** Invalid baud rate, set to default 115200"
		baud_rate=115200
	fi
	echo "Select baud rate: ${baud_rate}"

	v821_write_config_value "SELECT_BAUD_RATE" "${baud_rate}"
	return 0
}

function v821_quick_config()
{
	local top
	local py
	local tool
	local config

	top=$(v821_lunch_topdir)
	py="${top}/prebuilt/hostbuilt/python3.8/bin/python3"
	tool="${top}/tools/quick/quick_config"
	config="${top}/.buildconfig"

	[ -x "${py}" ] || py=python3

	if [ ! -f "${config}" ]; then
		echo "ERROR: ${config} not found, run './build.sh config' first"
		return 1
	fi

	"${py}" "${tool}" "${config}" --config "$1"
}

function v821_lunch_apply()
{
	local select_chip_alter_selected_chip
	local select_baud_rate
	local items=""
	local item
	# every model gets an explicit DDR config, so ext<->internal switches are symmetric
	local dram="dram_param_set_default"

	select_chip_alter_selected_chip=$(v821_read_config_value "SELECT_CHIP_VER")
	select_baud_rate=$(v821_read_config_value "SELECT_BAUD_RATE")

	if [ -z "${select_chip_alter_selected_chip}" ]; then
		echo "WARN: SELECT_CHIP_VER not set, skip chip quick_config"
		return 0
	fi

	echo "Setting quick_config for chip alter ${select_chip_alter_selected_chip}"
	case "${select_chip_alter_selected_chip}" in
		# V821 ext ddr with WBX suffix -> config_v821b
		V821MX-WBX)
			items="config_v821b"
			dram="dram_param_set_ext_ddr3"
			;;
		# V821 ext ddr with WB2 suffix -> config_v821wb2
		V821LX-WB2|V821MX-WB2)
			items="config_v821wb2"
			dram="dram_param_set_ext_ddr3"
			;;
		# V821 with WB2 suffix -> config_v821wb2
		V821M2-WB2|V821L2-WB2)
			items="config_v821wb2"
			;;
		# V821 with BXX/WBX suffix -> config_v821b
		V821L2-BXX|V821M2-WBX|V821L2-WBX|V821D2-WBX)
			items="config_v821b"
			;;
		# V821 with BL/BM/BD prefix sub-chip -> config_v821b
		V821BL2-XXX|V821BM2-WXX|V821BL2-WXX|V821BD2-WXX)
			items="config_v821b"
			;;
		# V821 with XXX/WXX suffix -> config_v821
		V821L2-XXX|V821M2-WXX|V821L2-WXX)
			items="config_v821"
			;;
		# V521 with WBX/BD prefix -> config_v821b
		V521D2-WBX|V521BD2-WXX)
			items="config_v821b"
			;;
		# V521 with WXX suffix -> config_v821
		V521D2-WXX)
			items="config_v821"
			;;
		*)
			echo "Unknown chip model: ${select_chip_alter_selected_chip}, using config_v821"
			items="config_v821"
			;;
	esac

	for item in ${items}; do
		v821_quick_config "${item}" || \
			echo "WARN: quick_config ${item} failed"
	done

	# Restore/set DRAM explicitly.  Without this, switching from an ext-DDR
	# model (LX-WB2/MX-WB2/MX-WBX) back to an internal one leaves the ext
	# dram_para behind, because config_v821*/wb2 do not touch [dram_para].
	v821_quick_config "${dram}" || \
		echo "WARN: quick_config ${dram} failed"

	if [ -n "${select_baud_rate}" ]; then
		echo "Setting quick_config for debug baud rate ${select_baud_rate}"
		v821_quick_config "config_debug_baud_${select_baud_rate}" || \
			echo "WARN: quick_config config_debug_baud_${select_baud_rate} failed"
	fi

	return 0
}

function v821_lunch_config()
{
	# only the v821 series has chip-model / baud selection
	if [ -n "${LICHEE_IC}" ] && [ "x${LICHEE_IC}" != "xv821" ]; then
		return 0
	fi

	# chip model is normally chosen from the ic menu of `./build.sh config`
	if [ -z "$(v821_read_config_value "SELECT_CHIP_VER")" ]; then
		v821_select_ic_model || return 1
		echo
	fi

	if [ -z "$(v821_read_config_value "SELECT_BAUD_RATE")" ]; then
		v821_select_baud_rate || return 1
		echo
	fi

	v821_lunch_apply
}

function v821_lunch_if_needed()
{
	[ -d "$(v821_lunch_topdir)/device/config/chips/v821" ] || return 0
	[ -f "$(v821_chip_config_file)" ] && return 0

	v821_lunch_config
}
