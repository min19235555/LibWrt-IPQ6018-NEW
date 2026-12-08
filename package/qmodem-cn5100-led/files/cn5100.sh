#!/bin/sh
#
# ZMTel CN5100 status LED profile for QModem.
#
# red:lte4g  - boot / no usable cellular network
# blue:lte5g - modem registered and signal is usable
# green:signal-* - four-bar CSQ indicator
#
# WiFi LEDs (green:wifi2g / green:wifi5g) are intentionally untouched.

. /usr/share/qmodem/modem_util.sh
. /lib/functions.sh

LED_RED="red:lte4g"
LED_BLUE="blue:lte5g"
LED_SIGNAL_WEAK="green:signal-weak"
LED_SIGNAL_NORMAL="green:signal-normal"
LED_SIGNAL_GOOD="green:signal-good"
LED_SIGNAL_STRONG="green:signal-strong"

ON_OFF="$1"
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

led_status_red()
{
	led_set "$LED_BLUE" 0
	led_set "$LED_RED" 1
	led_signal_level none
}

led_status_blue()
{
	local rssi="$1"
	local level=none

	if [ "$rssi" -ge 20 ] 2>/dev/null; then
		level=strong
	elif [ "$rssi" -ge 15 ] 2>/dev/null; then
		level=good
	elif [ "$rssi" -ge 10 ] 2>/dev/null; then
		level=normal
	elif [ "$rssi" -ge 1 ] 2>/dev/null; then
		level=weak
	fi

	led_set "$LED_RED" 0
	led_set "$LED_BLUE" 1
	led_signal_level "$level"
}

led_all_off()
{
	led_set "$LED_RED" 0
	led_set "$LED_BLUE" 0
	led_signal_level none
}

find_modem()
{
	local section path metric selected selected_metric=256

	AT_PORT=
	USE_UBUS_FLAG=

	for section in $(uci -q show qmodem | sed -n \
		-e 's/^qmodem\.\([A-Za-z0-9_]*\)=modem-device$/\1/p' \
		-e "s/^qmodem\.\([A-Za-z0-9_]*\)='modem-device'$/\1/p"); do
		path="$(uci -q get "qmodem.${section}.path")"
		[ -n "$path" ] && [ -e "$path" ] || continue

		metric="$(uci -q get "qmodem.${section}.metric")"
		case "$metric" in
			''|*[!0-9]*) metric=255 ;;
		esac
		if [ -z "$selected" ] || [ "$metric" -lt "$selected_metric" ]; then
			selected="$section"
			selected_metric="$metric"
		fi
	done

	[ -n "$selected" ] || return 1
	AT_PORT="$(uci -q get "qmodem.${selected}.at_port")"
	[ -n "$AT_PORT" ] || return 1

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

modem_registered()
{
	local cmd response stat

	# A missing or locked SIM cannot provide a usable network.
	response="$(at_cmd 'AT+CPIN?')"
	printf '%s\n' "$response" | grep -q 'CPIN: READY' || return 1

	# First establish that the modem is registered on a cellular network.
	for cmd in 'AT+CREG?' 'AT+CGREG?' 'AT+CEREG?'; do
		response="$(at_cmd "$cmd")"
		stat="$(printf '%s\n' "$response" | tr -d '\r' | awk '
			/\+[A-Z]*REG:/ {
				line = $0
				sub(/^[^:]*:/, "", line)
				gsub(/ /, "", line)
				n = split(line, value, ",")
				print (n >= 2 ? value[2] : value[1])
				exit
			}')"
		case "$stat" in
			1|5) return 0 ;;
		esac
	done

	# Fallback for modems that only expose packet-switched attachment.
	response="$(at_cmd 'AT+CGATT?')"
	stat="$(printf '%s\n' "$response" | tr -d '\r' | awk '
		/\+CGATT:/ {
			line = $0
			sub(/^[^:]*:/, "", line)
			gsub(/ /, "", line)
			print line
			exit
		}')"
	[ "$stat" = 1 ]
}

modem_csq()
{
	local response rssi

	response="$(at_cmd 'AT+CSQ')"
	rssi="$(printf '%s\n' "$response" | tr -d '\r' | awk -F'[:,]' '
		/\+CSQ:/ {
			gsub(/ /, "", $2)
			print $2
			exit
		}')"
	case "$rssi" in
		''|*[!0-9]*) return 1 ;;
	esac
	[ "$rssi" -ge 1 ] 2>/dev/null && [ "$rssi" -le 31 ] 2>/dev/null || return 1
	echo "$rssi"
}

if [ "$ON_OFF" = off ]; then
	led_all_off
	exit 0
fi

# Red is the safe initial state while QModem has not reported yet.
last_state=red
failed_polls=0
led_status_red

while true; do
	rssi=

	if find_modem && modem_registered; then
		# Do not look at CSQ until registration has been established.
		rssi="$(modem_csq)"
	fi

	if [ -n "$rssi" ]; then
		failed_polls=0
		last_state=blue
		led_status_blue "$rssi"
	elif [ "$last_state" = blue ] && [ "$failed_polls" -lt 1 ]; then
		# Hold blue for one poll so a single AT timeout does not flicker.
		failed_polls=$((failed_polls + 1))
	else
		failed_polls=0
		last_state=red
		led_status_red
	fi

	sleep 5
done
