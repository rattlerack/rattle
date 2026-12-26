#!/bin/bash
# mac.sh COMPILER OUTPUT CRATE...: builds these programs for macOS on arm64, in a copy of the sources with macOS's own files.
# `compiler/cli/rattle` is linked beside AnTT's library, for which it leaves the shims in OUTPUT.
set -euo pipefail
compiler=$1 output=$2; shift 2
cp -a . ../for-mac; cd ../for-mac
source bootstrap/steps.sh
lay_over macos library compiler logic bazel
name_macos compiler
rm -rf build/compiler
generate_sources
python3 - <<'P'
# The path in this header is all that the link reads of the library.
import struct
name = b'@executable_path/libantt.dylib\0'; name += b'\0' * (-len(name) % 8); size = 24 + len(name)
open('build/libantt.dylib', 'wb').write(struct.pack('<8I', 0xFEEDFACF, 0x100000C, 0, 6, 1, size, 0, 0) + struct.pack('<6I', 0xD, size, 24, 0, 0, 0) + name)
P
export TARGET=aarch64-macos
mkdir -p "$output" build/mac/std; status=0
compile "$compiler" build/mac/std library/std
for crate; do
  name=$(name "$crate"); folder=build/mac/$(tr / - <<< "$crate"); options=()
  cp -r build/mac/std "$folder"
  if [ "$crate" = compiler/cli/rattle ]; then options=(--image build/libantt.dylib); fi
  if (compile "$compiler" "$folder" "$crate" && link "$compiler" "$folder" "$name" "${options[@]}") 2>&1; then
    cp "$folder/$name" "$output/$(tr / - <<< "$crate")"
  else echo "FAILED $crate"; status=1; fi
  if [ "$crate" = compiler/cli/rattle ]; then source_step "$compiler" "$folder" compiler/antt shims; cp "$folder/antt.shims" "$output"; fi
done
# With THREADS, std's own tests of threads, each one file with what it prints.
if [ -n "${THREADS:-}" ]; then
  mkdir -p "$output/threads"
  while read -r file expected; do
    name=$(basename "${file%.*}"); [ "$name" != main ] || name=$(basename "$(dirname "${file%/src/main.rt}/x")")
    folder=build/mac/one; rm -rf "$folder"; cp -r build/mac/std "$folder"
    if step "$compiler" "$folder" "$name" object --baseline --interface "$folder/core.interface" --codegen-interface "$folder/core.codegen-interface" \
        --interface "$folder/std.interface" --codegen-interface "$folder/std.codegen-interface" \
        $([ "$name" != ending ] || echo "--interface $folder/access.interface --codegen-interface $folder/access.codegen-interface") "$file" &&
      link "$compiler" "$folder" "$name"; then
      cp "$folder/$name" "$output/threads/$name"
      if [ "$expected" = - ]; then : > "$output/threads/$name.expected"; else cp "$expected" "$output/threads/$name.expected"; fi
    else echo "FAILED $file"; status=1; fi
  done < ../.github/threads.txt
  rm -rf build/mac/one
fi
du -sm build/mac/*
(cd build/mac && find . -type f | LC_ALL=C sort | xargs sha256sum) > "$output/digests"
exit $status
