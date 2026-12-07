#!/bin/sh
# Generates every test menu into menus_test/ and compares it with the
# expected output in menus_correct/.
#
# The environment is pinned so results don't depend on the host:
#  - XDGMENUMAKER_TEST=1 reads .desktop files only from tests/applications
#    and (lower priority) tests/system/applications
#  - XDGMENUMAKER_TEST_ICONS makes icons be looked up only in a fixture
#    theme (tests/icons). It is set only for cases with icons enabled.
#    DISPLAY and WAYLAND_DISPLAY are unset, as there is no current GTK icon
#    theme without them.
#  - LC_ALL overrides any LANG/LC_* the user has set
#  - XDGMENUMAKERTERM fixes the terminal emulator
#  - PATH is only tests/bin, which holds an empty executable for each
#    TryExec program that the fixtures expect to be installed
#
# Usage: ./run-tests.sh [name...]   (run only the named cases; "errors"
#                                   runs the checks of error messages,
#                                   "config" those of the config file,
#                                   "nodisplay" the icon lookup without X)
#        REGENERATE=1 ./run-tests.sh   (overwrite menus_correct/ with output)

cd "$(dirname "$0")" || exit 2

PYTHON=${PYTHON:-python3}
# PATH is replaced when running xdgmenumaker, so find Python first
PYTHON=$(command -v "$PYTHON") || { echo "Python not found"; exit 2; }
MM=${MM:-../src/xdgmenumaker}

# name | locale | icon theme | arguments
#
# The icon theme is a directory in tests/ that icons are looked up in, or -
# for none. Only cases with icons enabled (-i) need one. no-icons doesn't
# exist, so no icon is found.
CASES='
amiwm               | en_US.UTF-8 | -        | -f amiwm
blackbox            | en_US.UTF-8 | -        | -f blackbox
compizboxmenu       | en_US.UTF-8 | -        | -f compizboxmenu
compizboxmenu_icons | en_US.UTF-8 | icons    | -if compizboxmenu
fluxbox             | en_US.UTF-8 | -        | -f fluxbox
fluxbox_icons       | en_US.UTF-8 | icons    | -f fluxbox -i
fluxbox_icons48     | en_US.UTF-8 | icons    | -f fluxbox -i -s 48
fluxbox_el          | el_GR.UTF-8 | -        | -f fluxbox
fluxbox_nosubmenu   | en_US.UTF-8 | -        | -f fluxbox -n
fluxbox_desktop     | en_US.UTF-8 | -        | -f fluxbox --desktop MATE:KDE
fvwm                | en_US.UTF-8 | -        | -f fvwm
icewm               | en_US.UTF-8 | -        | -f icewm
icewm_icons         | en_US.UTF-8 | icons    | -f icewm -i
icewm_de            | de_DE.UTF-8 | -        | -f icewm
jwm                 | en_US.UTF-8 | -        | -f jwm
jwm_icons           | en_US.UTF-8 | icons    | -f jwm -i
jwm_icons_maxsize   | en_US.UTF-8 | icons    | -f jwm -i --max-icon-size
jwm_icon_theme      | en_US.UTF-8 | icons    | -f jwm -i --icon-theme xdgmenumaker-test
jwm_fr              | fr_FR.UTF-8 | -        | -f jwm
openbox             | fr_FR.UTF-8 | -        | -f openbox
pekwm               | en_US.UTF-8 | -        | -f pekwm
pekwm_icons         | en_US.UTF-8 | icons    | -f pekwm -i
pekwm_icons_missing | en_US.UTF-8 | no-icons | -f pekwm -i
pekwm_dynamic       | en_US.UTF-8 | -        | -f pekwm --pekwm-dynamic
twm                 | en_US.UTF-8 | -        | -f twm
twm_titles          | en_US.UTF-8 | -        | -f twm --twm-titles
twm_titles_el       | el_GR.UTF-8 | -        | -f twm --twm-titles
windowmaker         | en_US.UTF-8 | -        | -f windowmaker
'

# true if the given locale is installed (locale -a spells UTF-8 as utf8)
have_locale() {
    want=$(echo "$1" | tr 'A-Z' 'a-z' | sed 's/utf-8/utf8/')
    locale -a 2>/dev/null | tr 'A-Z' 'a-z' | grep -qx "$want"
}

rm -rf menus_test
mkdir -p menus_test

echo "$CASES" | while IFS='|' read -r name loc icons args; do
    name=$(echo $name); loc=$(echo $loc); icons=$(echo $icons)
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
    if [ "$icons" = - ]; then
        icons=
    else
        icons=../tests/$icons
    fi
    # shellcheck disable=SC2086
    if ! env -u LANGUAGE -u DISPLAY -u WAYLAND_DISPLAY XDGMENUMAKER_TEST=1 \
            XDGMENUMAKER_TEST_ICONS="$icons" XDGMENUMAKERTERM=xterm \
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

# Errors must be reported on stderr with a non-zero exit status, and must
# not write anything to stdout, where the menu goes (a menu file, or a
# pipe menu in openbox and pekwm)
ERROR_CASES='
-f bogus
-f openbox -s x
-f openbox --bogus
-i
-f icewm > menu
'
if [ $# -eq 0 ] || case " $* " in *" errors "*) true ;; *) false ;; esac; then
    echo "$ERROR_CASES" | while read -r args; do
        [ -z "$args" ] && continue
        # shellcheck disable=SC2086
        env -u LANGUAGE -u DISPLAY -u WAYLAND_DISPLAY XDGMENUMAKER_TEST=1 \
            LC_ALL=C PATH="$PWD/bin" "$PYTHON" "$MM" $args \
            > menus_test/errors.out 2> menus_test/errors.err
        status=$?
        # every usage error exits with status 2
        if [ $status -ne 2 ] || [ -s menus_test/errors.out ] || \
                ! grep -q '^ERROR: ' menus_test/errors.err; then
            echo "FAIL: errors ($args: exit status $status," \
                "$(wc -l < menus_test/errors.out) line(s) on stdout)"
            echo "errors" >> menus_test/.failed
        else
            echo "PASS: errors ($args)"
        fi
    done
fi

# The terminal for Terminal=true entries can be set in
# ~/.config/xdgmenumaker.cfg; a broken file must only give a warning
if [ $# -eq 0 ] || case " $* " in *" config "*) true ;; *) false ;; esac; then
    for home in home-config home-bad-config; do
        env -u LANGUAGE -u DISPLAY -u WAYLAND_DISPLAY -u XDGMENUMAKERTERM \
            HOME="$PWD/$home" XDGMENUMAKER_TEST=1 LC_ALL=C PATH="$PWD/bin" \
            "$PYTHON" "$MM" -f fluxbox \
            > menus_test/config.out 2> menus_test/config.err
        status=$?
        case $home in
            home-config)
                grep -q '{test-terminal -e ' menus_test/config.out &&
                    [ ! -s menus_test/config.err ] ;;
            home-bad-config)
                grep -q '^WARNING: ' menus_test/config.err &&
                    ! grep -q 'test-terminal' menus_test/config.out ;;
        esac
        if [ $? -eq 0 ] && [ $status -eq 0 ] && [ -s menus_test/config.out ]; then
            echo "PASS: config ($home)"
        else
            echo "FAIL: config ($home: exit status $status)"
            sed 's/^/    /' menus_test/config.err
            echo "config" >> menus_test/.failed
        fi
    done
fi

# Without an X session or --icon-theme, icons are looked up in hicolor, in
# the usual places: here XDG_DATA_DIRS makes that tests/icons
if [ $# -eq 0 ] || case " $* " in *" nodisplay "*) true ;; *) false ;; esac; then
    env -u LANGUAGE -u DISPLAY -u WAYLAND_DISPLAY -u XDGMENUMAKER_TEST_ICONS \
        HOME="$PWD/home-config" XDG_DATA_HOME="$PWD/no-icons" \
        XDG_DATA_DIRS="$PWD" XDGMENUMAKER_TEST=1 XDGMENUMAKERTERM=xterm \
        LC_ALL=C PATH="$PWD/bin" "$PYTHON" "$MM" -i -f jwm \
        > menus_test/nodisplay.out 2> menus_test/nodisplay.err
    status=$?
    if [ $status -eq 0 ] && [ ! -s menus_test/nodisplay.err ] && grep -qF \
            "icon=\"$PWD/icons/hicolor/16x16/apps/utilities-terminal.png\"" \
            menus_test/nodisplay.out; then
        echo "PASS: nodisplay"
    else
        echo "FAIL: nodisplay (exit status $status)"
        sed 's/^/    /' menus_test/nodisplay.err
        echo "nodisplay" >> menus_test/.failed
    fi
fi

if [ -f menus_test/.failed ]; then
    echo
    echo "$(wc -l < menus_test/.failed) test(s) failed; full diffs in tests/menus_test/*.diff"
    exit 1
fi
