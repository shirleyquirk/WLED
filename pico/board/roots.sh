#!/bin/sh
# Turns certificates into what roots.c reads. Usage: roots.sh PEM... > roots.der
awk '/BEGIN/{b=""; on=1; next} /END/{on=0; print b} on{b=b $0}' "$@" | while read -r c; do echo "$c" | base64 -d; done
