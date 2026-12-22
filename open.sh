#!/bin/sh
# open.sh FILE BLOCK: opens a file in its app on the computer of the person at BLOCK. `rex open` sends it there from another
# host, but only through a terminal, the one it runs in or REX_BLOCK; and it refuses when there is nothing to send, so then
# this computer opens it.
app=$(rex block call -b "$2" size 2>/dev/null | sed -n 's/.*"owner":"\([^"]*\)".*/\1/p')
if said=$(rex ${app:+-C "$app"} open "$1" 2>&1); then echo "opened on your computer"; exit; fi
case $said in *"another computer"*) ;; *) echo "${said#Error: }" >&2; exit 1;; esac
if [ "$(uname)" = Darwin ]; then open "$1"; else xdg-open "$1"; fi && echo opened
