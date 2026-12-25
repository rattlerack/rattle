#!/bin/bash
# mac.sh COMPILER OUTPUT CRATE...: builds these programs for macOS on arm64, in a copy of the sources with macOS's own files.
# `compiler/cli/rattle` is linked beside AnTT's library, for which it leaves the shims in OUTPUT.
set -euo pipefail
compiler=$1 output=$2; shift 2
cp -a . ../for-mac; cd ../for-mac
(cd library/std/macos && find . -type f ! -name absent) | while read -r file; do
  mkdir -p "library/std/$(dirname "$file")"; cp --remove-destination "library/std/macos/$file" "library/std/$file"
done
while read -r file; do rm "library/std/$file"; done < library/std/macos/absent
# The compiler that builds the new one doesn't know the second target yet, so the sources can't name it.
python3 - <<'P'
import os
for top in ('compiler', 'library', 'build/compiler'):
    for d, _, ff in os.walk(top):
        for f in ff:
            p = os.path.join(d, f)
            if f in ('lib.rt', 'main.rt') and os.path.isfile(p):
                s = open(p).read(); t = s.replace('#![targets("x86_64-linux")]', '#![targets("x86_64-linux", "aarch64-macos")]')
                if s != t: os.remove(p); open(p, 'w').write(t)
# The path in this header is all that the link reads of the library.
import struct
name = b'@executable_path/libantt.dylib\0'; name += b'\0' * (-len(name) % 8); size = 24 + len(name)
open('build/libantt.dylib', 'wb').write(struct.pack('<8I', 0xFEEDFACF, 0x100000C, 0, 6, 1, size, 0, 0) + struct.pack('<6I', 0xD, size, 24, 0, 0, 0) + name)
P
source bootstrap/steps.sh
export TARGET=aarch64-macos
hash_logic | compiler/proving/logic-hashes/quote.sh > build/compiler/proving/logic-hashes/src/lib.rt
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
exit $status
