#!/bin/sh
#
# ZMTel CN5100 status LED profile for QModem.
#
# red:lte4g  - no internet (ping failed)
# blue:lte5g - internet reachable (ping succeeded)
# green:signal-* - RSRP bars read from QModem
#
# WiFi LEDs (green:wifi2g / green:wifi5g) are intentionally untouched.

. /usr/share/qmodem/modem_util.sh
. /usr/share/qmodem/led_scripts/connectivity.sh
. /lib/functions.sh

LED_RED="red:lte4g"
LED_BLUE="blue:lte5g"
LED_SIGNAL_WEAK="green:signal-weak"
LED_SIGNAL_NORMAL="green:signal-normal"
LED_SIGNAL_GOOD="green:signal-good"
LED_SIGNAL_STRONG="green:signal-strong"

ON_OFF="$1"
MODEM_CFG=
AT_PORT=
USE_UBUS_FLAG=

led_set()
{
	local name="$1"
	local value="$2"
	local path="/sys/class/leds/$name"
	local brightness

	[ -e "$path/brightness" ] || return 0
	echo none > "$path/trigger" 2>/dev/null
	if [ "$value" = 1 ]; then
		brightness="$(cat "$path/max_brightness" 2>/dev/null)"
		[ -n "$brightness" ] || brightness=1
	else
		brightness=0
	fi
	echo "$brightness" > "$path/brightness" 2>/dev/null
}

led_signal_level()
{
	local level="$1"

	led_set "$LED_SIGNAL_WEAK" 0
	led_set "$LED_SIGNAL_NORMAL" 0
	led_set "$LED_SIGNAL_GOOD" 0
	led_set "$LED_SIGNAL_STRONG" 0

	case "$level" in
		weak)
			led_set "$LED_SIGNAL_WEAK" 1
			;;
		normal)
			led_set "$LED_SIGNAL_WEAK" 1
			led_set "$LED_SIGNAL_NORMAL" 1
			;;
		good)
			led_set "$LED_SIGNAL_WEAK" 1
			led_set "$LED_SIGNAL_NORMAL" 1
			led_set "$LED_SIGNAL_GOOD" 1
			;;
		strong)
			led_set "$LED_SIGNAL_WEAK" 1
			led_set "$LED_SIGNAL_NORMAL" 1
			led_set "$LED_SIGNAL_GOOD" 1
			led_set "$LED_SIGNAL_STRONG" 1
			;;
	esac
}

led_signal_rsrp()
{
	local rsrp="$1"
	local level=none

	if [ -n "$rsrp" ]; then
		level="$(awk -v v="$rsrp" 'BEGIN {
			if (v >= -90) print "strong";
			else if (v >= -100) print "good";
			else if (v >= -110) print "normal";
			else if (v >= -140) print "weak";
		}')"
		[ -n "$level" ] || level=none
	fi
	led_signal_level "$level"
}

led_status_red()
{
	led_set "$LED_BLUE" 0
	led_set "$LED_RED" 1
	led_signal_rsrp "$1"
}

led_status_blue()
{
	led_set "$LED_RED" 0
	led_set "$LED_BLUE" 1
	led_signal_rsrp "$1"
}

led_all_off()
{
	led_set "$LED_RED" 0
	led_set "$LED_BLUE" 0
	led_signal_level none
}

find_modem()
{
	local section path at_port metric selected selected_at_port selected_metric=256

	MODEM_CFG=
	AT_PORT=
	USE_UBUS_FLAG=

	for section in $(uci -q show qmodem | sed -n \
		-e 's/^qmodem\.\([A-Za-z0-9_]*\)=modem-device$/\1/p' \
		-e "s/^qmodem\.\([A-Za-z0-9_]*\)='modem-device'$/\1/p"); do
		path="$(uci -q get "qmodem.${section}.path")"
		[ -n "$path" ] && [ -e "$path" ] || continue

		at_port="$(uci -q get "qmodem.${section}.at_port")"
		[ -n "$at_port" ] || continue

		metric="$(uci -q get "qmodem.${section}.metric")"
		case "$metric" in
			''|*[!0-9]*) metric=255 ;;
		esac
		if [ -z "$selected" ] || [ "$metric" -lt "$selected_metric" ]; then
			selected="$section"
			selected_at_port="$at_port"
			selected_metric="$metric"
		fi
	done

	[ -n "$selected" ] || return 1
	MODEM_CFG="$selected"
	AT_PORT="$selected_at_port"
	case "$(uci -q get "qmodem.${selected}.use_ubus")" in
		0) USE_UBUS_FLAG= ;;
		*) USE_UBUS_FLAG=-u ;;
	esac
	return 0
}

at_cmd()
{
	[ -n "$AT_PORT" ] || return 1
	use_ubus_flag="$USE_UBUS_FLAG"
	at "$AT_PORT" "$1" 2>/dev/null
}

sim_ready()
{
	local response

	response="$(at_cmd 'AT+CPIN?')"
	printf '%s\n' "$response" | grep -q 'CPIN: READY'
}

network_ready()
{
	local response line oper

	response="$(at_cmd 'AT+COPS?')"
	line="$(printf '%s\n' "$response" | tr -d '\r' | grep '+COPS:' | head -n 1)"
	[ -n "$line" ] || return 1

	line="${line#*:}"
	oper="$(printf '%s' "$line" | awk -F',' '{print $3}')"
	oper="${oper#\"}"
	oper="${oper%\"}"
	oper="$(printf '%s' "$oper" | tr -d ' ')"

	[ -n "$oper" ]
}

modem_rsrp()
{
	local json

	[ -n "$MODEM_CFG" ] || return 1
	json="$(/usr/share/qmodem/modem_ctrl.sh cell_info "$MODEM_CFG" 2>/dev/null)"
	[ -n "$json" ] || return 1

	printf '%s\n' "$json" | jq -r '
		.modem_info[]?
		| select((.key // "") == "RSRP")
		| .value // empty
	' 2>/dev/null | tr -d 'dBm ' | awk '
		/^-?[0-9]+([.][0-9]+)?$/ {
			value = $1 + 0
			if (value < 0 && value > max)
				max = value
		}
		END {
			if (max > -999)
				printf "%.0f\n", max
		}'
}

internet_up()
{
	qmodem_connectivity_ping 223.5.5.5 1 && return 0
	qmodem_connectivity_ping 119.29.29.29 1 && return 0
	qmodem_connectivity_ping 1.1.1.1 1 && return 0
	return 1
}

if [ "$ON_OFF" = off ]; then
	led_all_off
	exit 0
fi

last_internet=0
failed_polls=0
led_status_red ""

while true; do
	rsrp=

	# Signal bars are only valid after SIM and network registration.
	# QModem can keep returning a stale RSRP when the SIM is removed.
	if find_modem && sim_ready && network_ready; then
		rsrp="$(modem_rsrp)"
	fi

	if internet_up; then
		internet=1
		failed_polls=0
	elif [ "$last_internet" = 1 ] && [ "$failed_polls" -lt 1 ]; then
		# Hold blue for one poll so a single ping timeout does not flicker.
		internet=1
		failed_polls=$((failed_polls + 1))
	else
		internet=0
		failed_polls=0
	fi

	if [ "$internet" = 1 ]; then
		led_status_blue "$rsrp"
	else
		led_status_red "$rsrp"
	fi

	last_internet="$internet"
	sleep 5
done
