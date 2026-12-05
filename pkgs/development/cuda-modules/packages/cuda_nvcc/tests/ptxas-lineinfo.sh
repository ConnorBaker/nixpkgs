mkdir 'source tree'
printf '%s\n' '// device source' > 'source tree/test.cu'
cat > input.ptx << EOF
.version 8.0
.target sm_80
.address_size 64
.file 1 "$PWD/source tree/test.cu"
.visible .entry test() {
  .loc 1 1 0
  ret;
}
EOF
printf '%s\n' '-arch=sm_80 -lineinfo "input.ptx" -o "file output.cubin"' > ptxas.optf

# Cross a ULEB128 size boundary in the raw line table.
for mtime in 1 1900000000; do
  touch -d "@$mtime" 'source tree/test.cu'
  BUILD_PATH_PREFIX_MAP= ptxas --options-file=ptxas.optf
  mv 'file output.cubin' "$mtime.cubin"
done
cmp 1.cubin 1900000000.cubin
readelf --debug-dump=rawline 1.cubin | grep -F "$PWD/source tree"

cp input.ptx 'input=with spaces.ptx'
printf '%s\n' '-lineinfo "input=with spaces.ptx" -o "mapped.cubin"' > inner.optf
printf '%s\n' '-arch=sm_80 --options-file=inner.optf' > outer.optf
# An option value can also name a readable PTX file in the working directory.
cp input.ptx wb
BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas --force-store-cache wb -optf outer.optf
readelf --debug-dump=rawline mapped.cubin > mapped.txt
grep -F /usr/src/cuda-test mapped.txt
grep -F test.cu mapped.txt
if grep -F "$PWD/source tree" mapped.txt; then
  nixErrorLog "ptxas retained an explicitly remapped source path"
  exit 1
fi

# Stage only the quoted-comma input field. Its padded sibling still names a
# nested include, which supplies the output name and the line-info flag.
printf '%s\n' 'input.ptx' > 'input,list.optf'
printf '%s\n' '-lineinfo --output-file=list.cubin' > leaf.optf
printf '%s\n' '--options-file=leaf.optf' > sibling.optf
list=$' sibling.optf , , "",\t"in"put",list".optf  ,'
"$toolkit/bin/.ptxas-wrapped" -arch=sm_80 --options-file="$list"
readelf --debug-dump=rawline list.cubin | grep -F "$PWD/source tree"
rm list.cubin
BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas -arch=sm_80 --options-file="$list"
readelf --debug-dump=rawline list.cubin | grep -F /usr/src/cuda-test

# The input rewrite forces a new options file. Preserve the literal
# backslash-quote in both filenames and trim the unquoted escaped edge blanks.
cp input.ptx 'source\"name.ptx'
printf '%s\n' '-lineinfo source\\\"name.ptx -o \ mapped\\\"name.cubin\  -arch=sm_80' > edge.optf
BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas -optf edge.optf
readelf --debug-dump=rawline 'mapped\"name.cubin' | grep -F /usr/src/cuda-test

# Replaying a terminal backslash must not append a quote to the output name.
printf '%s\n' '-arch=sm_80 -lineinfo input.ptx -o ending\\' > edge.optf
BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas -optf edge.optf
readelf --debug-dump=rawline 'ending\' | grep -F /usr/src/cuda-test

# The short -O never consumes the following filename.
BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas -arch=sm_80 -lineinfo -O input.ptx -o short-o.cubin
readelf --debug-dump=rawline short-o.cubin | grep -F /usr/src/cuda-test

vendor="$toolkit/bin/.ptxas-wrapped"

# VT and FF occur inside the architecture spelling even when rewriting the PTX.
for byte in $'\v' $'\f'; do
  printf '%s%s%s\n' '-arch=sm_80' "$byte" '-lineinfo input.ptx -o invalid.cubin' > invalid.optf
  vendorStatus=0
  (exec -a ptxas "$vendor" --options-file=invalid.optf) 2>vendor.err || vendorStatus=$?
  wrapperStatus=0
  BUILD_PATH_PREFIX_MAP="/virtual=$PWD/source tree" ptxas --options-file=invalid.optf 2>wrapper.err || wrapperStatus=$?
  [[ $vendorStatus != 0 && $wrapperStatus == "$vendorStatus" && ! -e invalid.cubin ]]
  cmp vendor.err wrapper.err
done

# A terminal NUL still permits remapping the PTX before assembly.
printf '%s\0' '-arch=sm_80 -lineinfo input.ptx -o terminated.cubin' > terminated.optf
"$vendor" -optf terminated.optf
readelf --debug-dump=rawline terminated.cubin | grep -F "$PWD/source tree"
rm terminated.cubin
BUILD_PATH_PREFIX_MAP="/virtual=$PWD/source tree" ptxas -optf terminated.optf
readelf --debug-dump=rawline terminated.cubin | grep -F /virtual

# The vendor ignores the later output option following an interior NUL.
# The adapter declines before executing the vendor with any rewritten input.
printf '%s\0%s\n' '-arch=sm_80 -lineinfo input.ptx -o invalid.cubin' ' -o discarded.cubin' > invalid.optf
"$vendor" -optf invalid.optf
[[ -s invalid.cubin && ! -e discarded.cubin ]]
rm invalid.cubin
if BUILD_PATH_PREFIX_MAP="/virtual=$PWD/source tree" ptxas --options-file=invalid.optf 2>wrapper.err; then
  nixErrorLog "expected an error for a NUL in an options file"
  exit 1
fi
grep -F 'a CUDA options file contains an interior NUL byte' wrapper.err
[[ ! -e invalid.cubin && ! -e discarded.cubin ]]

# The hidden option embeds its operand verbatim in .nv.host. Use the same PTX
# as the payload and the source, so a mistaken rewrite of either is observable.
diagnostic=$("$vendor" --nv-host 2>&1 || :)
if [[ $diagnostic == *"argument expected after '--nv-host'"* ]]; then
  cp -- input.ptx -host-payload
  "$vendor" -arch=sm_80 -lineinfo --nv-host input.ptx input.ptx -o raw-host.cubin
  readelf -x .nv.host raw-host.cubin > raw-host.txt
  for payload in input.ptx -host-payload; do
    printf '%s\n' "--nv-host $payload -arch=sm_80 -lineinfo input.ptx -o host.cubin" > host.optf
    BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas -optf host.optf
    readelf -x .nv.host host.cubin > host.txt
    cmp raw-host.txt host.txt
    readelf --debug-dump=rawline host.cubin | grep -F /usr/src/cuda-test
  done
fi

# PTX retains backslashes literally. The prefix still needs to be remapped.
sed 's|test\.cu"$|nested\\\\test.cu"|' input.ptx > backslash.ptx
BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas -arch=sm_80 -lineinfo backslash.ptx -o backslash.cubin <&-
readelf --debug-dump=rawline backslash.cubin | grep -F '/usr/src/cuda-test/nested'
BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas -arch=sm_80 -lineinfo - -o stdin.cubin < backslash.ptx
cmp backslash.cubin stdin.cubin
for assembler in "$vendor" ptxas; do
  if BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" "$assembler" -arch=sm_80 - - -o repeated-stdin.cubin < input.ptx 2> repeated-stdin.err; then
    nixErrorLog "expected the second stdin operand to receive EOF"
    exit 1
  fi
  grep -F 'Missing .version directive' repeated-stdin.err
done

BUILD_PATH_PREFIX_MAP="/usr/src/cuda-test=$PWD/source tree" ptxas missing.ptx --help > help.txt
grep -F -- '--generate-line-info' help.txt

# A quote in the mapped filename cannot be written back into inline PTX.
unrepresentable="/usr/src/\"cuda-test=$PWD/source tree"
inline="--input-as-string=$(<input.ptx)"
BUILD_PATH_PREFIX_MAP="$unrepresentable" ptxas "$inline" --help > inline-help.txt
cmp help.txt inline-help.txt
if BUILD_PATH_PREFIX_MAP="$unrepresentable" ptxas -arch=sm_80 "$inline" -o inline.cubin 2> inline.err; then
  nixErrorLog "expected the inline PTX rewrite to fail when assembling"
  exit 1
fi
grep -F 'cannot represent a double quote in a PTX filename' inline.err

# Nonzero timestamps explicitly set by the PTX generator carry through.
sed 's/test\.cu"$/test.cu", 12345, 42/' input.ptx > explicit.ptx
ptxas -arch=sm_80 -lineinfo -o explicit.cubin explicit.ptx
readelf --debug-dump=rawline explicit.cubin | grep -E '12345[[:space:]]+42[[:space:]]+test\.cu'

# PTX allows hexadecimal and binary integer literals with an unsigned suffix.
sed -e 's/\.file 1 /.file 0x1 /' -e 's/test\.cu"$/test.cu", 0B0U, 42/' input.ptx > zero.ptx
ptxas -arch=sm_80 -lineinfo -o zero.cubin zero.ptx
if "$checksZeroTimestamp"; then
  readelf --debug-dump=rawline zero.cubin | grep -E '[[:space:]]1[[:space:]]+42[[:space:]]+test\.cu'
fi
