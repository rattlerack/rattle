#!/bin/bash
# mac.sh COMPILER OUTPUT CRATE...: builds these programs for macOS on arm64, in a copy of the sources with macOS's own files.
set -euo pipefail
compiler=$1 output=$2; shift 2
cp -a . ../for-mac; cd ../for-mac
(cd library/std/macos && find . -type f ! -name absent) | while read -r file; do
  mkdir -p "library/std/$(dirname "$file")"; cp --remove-destination "library/std/macos/$file" "library/std/$file"
done
while read -r file; do rm "library/std/$file"; done < library/std/macos/absent
source bootstrap/steps.sh
export TARGET=aarch64-macos
mkdir -p "$output" build/mac/std; status=0
compile "$compiler" build/mac/std library/std
for crate; do
  name=$(name "$crate"); folder=build/mac/$name
  cp -r build/mac/std "$folder"
  if (compile "$compiler" "$folder" "$crate" && link "$compiler" "$folder" "$name") 2>&1; then cp "$folder/$name" "$output"; else echo "FAILED $crate"; status=1; fi
done
exit $status
