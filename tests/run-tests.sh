#!/bin/sh
# Generates every test menu into menus_test/ and compares it with the
# expected output in menus_correct/.
#
# The environment is pinned so results don't depend on the host:
#  - XDGMENUMAKER_TEST=1 reads .desktop files only from tests/applications
#    and (lower priority) tests/system/applications, and looks icons up
#    only in the fixture theme under tests/icons (which also works
#    without an X session)
#  - LC_ALL overrides any LANG/LC_* the user has set
#  - XDGMENUMAKERTERM fixes the terminal emulator
#  - PATH is only tests/bin, which holds an empty executable for each
#    TryExec program that the fixtures expect to be installed
#
# Usage: ./run-tests.sh [name...]   (run only the named cases)
#        REGENERATE=1 ./run-tests.sh   (overwrite menus_correct/ with output)

cd "$(dirname "$0")" || exit 2

PYTHON=${PYTHON:-python3}
# PATH is replaced when running xdgmenumaker, so find Python first
PYTHON=$(command -v "$PYTHON") || { echo "Python not found"; exit 2; }
MM=${MM:-../src/xdgmenumaker}

# name | locale | arguments
CASES='
amiwm               | en_US.UTF-8 | -f amiwm
blackbox            | en_US.UTF-8 | -f blackbox
compizboxmenu       | en_US.UTF-8 | -f compizboxmenu
compizboxmenu_icons | en_US.UTF-8 | -if compizboxmenu
fluxbox             | en_US.UTF-8 | -f fluxbox
fluxbox_icons       | en_US.UTF-8 | -f fluxbox -i
fluxbox_icons48     | en_US.UTF-8 | -f fluxbox -i -s 48
fluxbox_el          | el_GR.UTF-8 | -f fluxbox
fluxbox_nosubmenu   | en_US.UTF-8 | -f fluxbox -n
fvwm                | en_US.UTF-8 | -f fvwm
icewm               | en_US.UTF-8 | -f icewm
icewm_icons         | en_US.UTF-8 | -f icewm -i
icewm_de            | de_DE.UTF-8 | -f icewm
jwm                 | en_US.UTF-8 | -f jwm
jwm_icons           | en_US.UTF-8 | -f jwm -i
jwm_icons_maxsize   | en_US.UTF-8 | -f jwm -i --max-icon-size
jwm_fr              | fr_FR.UTF-8 | -f jwm
openbox             | fr_FR.UTF-8 | -f openbox
pekwm               | en_US.UTF-8 | -f pekwm
pekwm_icons         | en_US.UTF-8 | -f pekwm -i
pekwm_dynamic       | en_US.UTF-8 | -f pekwm --pekwm-dynamic
twm                 | en_US.UTF-8 | -f twm
twm_titles          | en_US.UTF-8 | -f twm --twm-titles
twm_titles_el       | el_GR.UTF-8 | -f twm --twm-titles
windowmaker         | en_US.UTF-8 | -f windowmaker
'

# true if the given locale is installed (locale -a spells UTF-8 as utf8)
have_locale() {
    want=$(echo "$1" | tr 'A-Z' 'a-z' | sed 's/utf-8/utf8/')
    locale -a 2>/dev/null | tr 'A-Z' 'a-z' | grep -qx "$want"
}

rm -rf menus_test
mkdir -p menus_test

echo "$CASES" | while IFS='|' read -r name loc args; do
    name=$(echo $name); loc=$(echo $loc)
    [ -z "$name" ] && continue
    if [ $# -gt 0 ]; then
        case " $* " in *" $name "*) ;; *) continue ;; esac
    fi
    if ! have_locale "$loc"; then
        echo "SKIP: $name (locale $loc not installed)"
        continue
    fi
    case "$args" in
        *--max-icon-size*)
            if ! "$PYTHON" -c 'import PIL' 2>/dev/null; then
                echo "SKIP: $name (Pillow not installed)"
                continue
            fi
            ;;
    esac
    # shellcheck disable=SC2086
    if ! env -u LANGUAGE XDGMENUMAKER_TEST=1 XDGMENUMAKERTERM=xterm \
            LC_ALL="$loc" PATH="$PWD/bin" "$PYTHON" "$MM" $args \
            > "menus_test/$name" 2> "menus_test/$name.err"; then
        echo "FAIL: $name (exited with an error)"
        sed 's/^/    /' "menus_test/$name.err"
        echo "$name" >> menus_test/.failed
        continue
    fi
    # XML formats must always be well-formed, even when regenerating
    case "$name" in
        jwm*|openbox*|compizboxmenu*)
            # compizboxmenu output has no single root element without
            # a submenu, so wrap it in one
            if ! { echo '<root>'; grep -v '^<?xml' "menus_test/$name"; \
                    echo '</root>'; } | "$PYTHON" -c \
                    'import sys, xml.dom.minidom; xml.dom.minidom.parse(sys.stdin)' \
                    2> "menus_test/$name.err"; then
                echo "FAIL: $name (not well-formed XML)"
                tail -n 1 "menus_test/$name.err" | sed 's/^/    /'
                echo "$name" >> menus_test/.failed
                continue
            fi
            ;;
    esac
    if [ -n "$REGENERATE" ]; then
        cp "menus_test/$name" "menus_correct/$name"
        echo "REGENERATED: $name"
    elif diff -u "menus_correct/$name" "menus_test/$name" \
            > "menus_test/$name.diff"; then
        echo "PASS: $name"
    else
        echo "FAIL: $name"
        head -n 40 "menus_test/$name.diff" | sed 's/^/    /'
        echo "$name" >> menus_test/.failed
    fi
done

if [ -f menus_test/.failed ]; then
    echo
    echo "$(wc -l < menus_test/.failed) test(s) failed; full diffs in tests/menus_test/*.diff"
    exit 1
fi
