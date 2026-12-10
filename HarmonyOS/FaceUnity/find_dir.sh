#!/bin/bash

script_path=$(readlink -f "$0")
script_dir=$(dirname "$script_path")

root_dir=${script_dir}/../oh_modules/.ohpm

for candidate in "${root_dir}"/wrapper@*/oh_modules/wrapper; do
  if [[ -d "${candidate}" ]]; then
    (cd "${candidate}" && pwd -P)
    exit 0
  fi
done

exit 1
