#!/bin/sh
# Run on a Mac: builds palmtopd for both chip types and packs the helper.
#   sh build.sh 1.0.0      -> out/palmtop-helper-1.0.0.tar.gz (release asset), out/install.sh (goes to the repo root)
set -e
VER=${1:?version}
cd "$(dirname "$0")"; rm -rf out; mkdir -p out/pack
clang -O2 -fobjc-arc -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -framework Cocoa -framework IOKit -o out/pack/palmtopd palmtopd.m
codesign --force -s - out/pack/palmtopd
cp watch.sh hidpi.sh helper.pl uninstall.sh out/pack/
chmod 755 out/pack/*
COPYFILE_DISABLE=1 tar -czf "out/palmtop-helper-$VER.tar.gz" -C out/pack .
SUM=$(shasum -a 256 "out/palmtop-helper-$VER.tar.gz" | cut -d' ' -f1)
sed -e "s/@VER@/$VER/" -e "s/@SUM@/$SUM/" install.sh > out/install.sh
file out/pack/palmtopd; echo "$VER $SUM"
