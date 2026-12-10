#!/system/bin/sh
# v2507a_charge_boost · customize.sh (systemless, zero /system mounts)
umask 022

# Ensure legacy /system directory is never left over on in-place upgrades
[ -d "$MODPATH/system" ] && rm -rf "$MODPATH/system" 2>/dev/null

_set_exec() {
	[ -f "$1" ] || return 0
	if command -v set_perm >/dev/null 2>&1; then
		set_perm "$1" 0 0 0755
	else
		chown 0:0 "$1" 2>/dev/null
		chmod 0755 "$1" 2>/dev/null
	fi
}

_set_exec "$MODPATH/bin/vfcs_boost"
_set_exec "$MODPATH/service.sh"
_set_exec "$MODPATH/action.sh"
_set_exec "$MODPATH/logdump.sh"
_set_exec "$MODPATH/uninstall.sh"
if [ -f "$MODPATH/bin/shortcut.apk" ]; then
	if command -v set_perm >/dev/null 2>&1; then
		set_perm "$MODPATH/bin/shortcut.apk" 0 0 0644
	else
		chown 0:0 "$MODPATH/bin/shortcut.apk" 2>/dev/null
		chmod 0644 "$MODPATH/bin/shortcut.apk" 2>/dev/null
	fi
fi
