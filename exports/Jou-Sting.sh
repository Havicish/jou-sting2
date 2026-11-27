#!/bin/sh
printf '\033c\033]0;%s\a' Jou-Sting
base_path="$(dirname "$(realpath "$0")")"
"$base_path/Jou-Sting.x86_64" "$@"
