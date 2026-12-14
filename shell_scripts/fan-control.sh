#!/bin/sh

# =====================================
# Orange Pi Zero 3 H618 PWM温控风扇
# PWM通道：PWM2  引脚：PH2  频率：25kHz
# =====================================

PWM_CHIP="/sys/class/pwm/pwmchip0"
PWM_NUM="2"
PWM_PATH="$PWM_CHIP/pwm$PWM_NUM"
PERIOD=40000
TEMP_FILE="/sys/class/thermal/thermal_zone0/temp"

# 温度阈值（升档点）
T0=45
T1=50
T2=55
T3=60
T4=65
HYST=3

# 档位 -> 转速(%)
speed_of_level() {
    case $1 in
        0) echo 0 ;;
        1) echo 35 ;;
        2) echo 50 ;;
        3) echo 65 ;;
        4) echo 80 ;;
        5) echo 100 ;;
    esac
}

init_level() {
    local t=$1
    if [ "$t" -lt $T0 ]; then LEVEL=0
    elif [ "$t" -lt $T1 ]; then LEVEL=1
    elif [ "$t" -lt $T2 ]; then LEVEL=2
    elif [ "$t" -lt $T3 ]; then LEVEL=3
    elif [ "$t" -lt $T4 ]; then LEVEL=4
    else LEVEL=5
    fi
}

update_level() {
    local t=$1
    local cur=$LEVEL
    local new=$cur
    # 升档
    case $cur in
        0) [ "$t" -ge $T0 ] && new=1 ;;
        1) [ "$t" -ge $T1 ] && new=2 ;;
        2) [ "$t" -ge $T2 ] && new=3 ;;
        3) [ "$t" -ge $T3 ] && new=4 ;;
        4) [ "$t" -ge $T4 ] && new=5 ;;
    esac
    # 未升档时才判断降档（需低于对应阈值 HYST 度）
    if [ "$new" -eq "$cur" ]; then
        case $cur in
            1) [ "$t" -lt $((T0 - HYST)) ] && new=0 ;;
            2) [ "$t" -lt $((T1 - HYST)) ] && new=1 ;;
            3) [ "$t" -lt $((T2 - HYST)) ] && new=2 ;;
            4) [ "$t" -lt $((T3 - HYST)) ] && new=3 ;;
            5) [ "$t" -lt $((T4 - HYST)) ] && new=4 ;;
        esac
    fi
    LEVEL=$new
}

if [ ! -d "$PWM_CHIP" ]; then
    logger -t fan-control "错误：PWM控制器不存在"
    exit 1
fi

if [ ! -d "$PWM_PATH" ]; then
    echo "$PWM_NUM" > "$PWM_CHIP/export" || exit 1
    sleep 1
fi

echo 0 > "$PWM_PATH/enable" 2>/dev/null
echo "$PERIOD" > "$PWM_PATH/period"

TEMP=$(cat "$TEMP_FILE" 2>/dev/null)
if [ -z "$TEMP" ]; then
    logger -t fan-control "错误：无法读取CPU温度，按最低档启动"
    TEMP=0
fi
TEMP=$((TEMP / 1000))
init_level "$TEMP"
SPEED=$(speed_of_level "$LEVEL")
echo $((PERIOD * SPEED / 100)) > "$PWM_PATH/duty_cycle"
echo 1 > "$PWM_PATH/enable"

LAST_LEVEL=$LEVEL
logger -t fan-control "风扇控制启动 CPU温度=${TEMP}℃ 档位=$LEVEL 转速=${SPEED}%"

while true
do
    TEMP=$(cat "$TEMP_FILE" 2>/dev/null)
    if [ -z "$TEMP" ]; then
        logger -t fan-control "错误：无法读取CPU温度"
        sleep 5
        continue
    fi
    TEMP=$((TEMP / 1000))
    update_level "$TEMP"
    if [ "$LEVEL" -ne "$LAST_LEVEL" ]; then
        SPEED=$(speed_of_level "$LEVEL")
        echo $((PERIOD * SPEED / 100)) > "$PWM_PATH/duty_cycle"
        logger -t fan-control "CPU温度=${TEMP}℃ 档位 ${LAST_LEVEL}->${LEVEL} 转速=${SPEED}%"
        LAST_LEVEL=$LEVEL
    fi
    sleep 5
done
