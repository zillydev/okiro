#!/bin/sh
set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
umask 077
rule=/etc/sudoers.d/okiro-pmset

usage() {
    echo "Usage: $0 --check | --install | --uninstall"
    echo "Run --install or --uninstall explicitly with sudo from your account."
    echo "End any okiro session before removing permission to restore sleep."
}

[ "$#" -eq 1 ] || { usage >&2; exit 2; }
case $1 in
    --check)
        if [ -f "$rule" ]; then
            echo "okiro pmset rule present at $rule"
            exit 0
        fi
        echo "okiro pmset rule missing or inaccessible" >&2
        exit 1
        ;;
    --install|--uninstall) ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

[ "$(id -u)" -eq 0 ] || { usage >&2; exit 1; }
if [ "$1" = --uninstall ]; then
    if ! /usr/bin/pmset -a disablesleep 0; then
        echo "Cannot restore system sleep. Keeping $rule in place." >&2
        exit 1
    fi
    rm -f "$rule"
    echo "Removed $rule"
    exit 0
fi

user=${SUDO_USER:-$(id -un)}
case $user in
    ''|root|[!A-Za-z_]*|*[!A-Za-z0-9_.-]*|ALL)
        echo "Run the installer with sudo from a non-root account with a standard short name." >&2
        exit 1 ;;
esac
[ "$(id -un "$user")" = "$user" ] || exit 1
[ -d /etc/sudoers.d ] || { echo "Missing /etc/sudoers.d" >&2; exit 1; }
tmp=$(mktemp /etc/sudoers.d/.okiro-pmset.XXXXXXXX)
trap 'rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf '%s ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n' "$user" > "$tmp"
chown root:wheel "$tmp"
chmod 0440 "$tmp"
visudo -cf "$tmp"
mv -f "$tmp" "$rule"
echo "Installed $rule for $user"
