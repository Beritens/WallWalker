#!/usr/bin/env bash
# Runs the bunny-hop test at several render framerates and checks that the
# player ends up in the same place. Physics stays at 60 Hz; only the render
# framerate (_process rate) changes, like players with different monitors.
#
# Usage: tests/run_bhop_framerate_test.sh [godot-binary]
set -u
GODOT="${1:-${GODOT:-godot}}"
cd "$(dirname "$0")/.."

FPS_LIST=(20 30 60 144 240 500)
TOLERANCE=5.0   # pixels of horizontal distance allowed between framerates
MAX_STILL=0.05  # max fraction of rendered frames on the ground where the body doesn't move

results=()
stutter=0
for fps in "${FPS_LIST[@]}"; do
	line=$("$GODOT" --headless --path . --fixed-fps "$fps" \
		--scene res://tests/bhop_framerate_test.tscn 2>&1 | grep '^RESULT' | tail -1)
	if [[ -z "$line" ]]; then
		echo "fps=$fps: no RESULT (test crashed?)"; exit 2
	fi
	printf 'fps=%-4s %s\n' "$fps" "$line"
	results+=("$(sed -E 's/.* x=([-0-9.]+).*/\1/' <<<"$line")")
	still=$(sed -E 's/.* ground_still=([0-9.]+).*/\1/' <<<"$line")
	# Above 60 FPS there are more frames than physics ticks; the walking body
	# must still move every frame (interpolated), or the camera stutters.
	if (( fps > 60 )) && awk -v s="$still" -v m="$MAX_STILL" 'BEGIN { exit !(s > m) }'; then
		echo "  -> body stands still on $still of ground frames at ${fps} FPS (stutter)"
		stutter=1
	fi
done

min=$(printf '%s\n' "${results[@]}" | sort -g | head -1)
max=$(printf '%s\n' "${results[@]}" | sort -g | tail -1)
spread=$(awk -v a="$min" -v b="$max" 'BEGIN { printf "%.1f", b - a }')
echo "spread in final x across framerates: ${spread}px (tolerance ${TOLERANCE}px)"
if awk -v s="$spread" -v t="$TOLERANCE" 'BEGIN { exit !(s > t) }'; then
	echo "FAIL: bunny-hop distance depends on framerate"; exit 1
fi
if (( stutter )); then
	echo "FAIL: walking body isn't interpolated between physics ticks"; exit 1
fi
echo "PASS"
