# Runs a command twice and compares the two outputs.
twice() {
  local output="$1"
  shift
  "$@" -o "$output"
  mv "$output" first
  "$@" -o "$output"
  if ! cmp first "$output"; then
    nixErrorLog "$* wrote a different $output the second time"
    exit 1
  fi
}
twice kernel.o nvcc -arch="$arch" -c kernel.cu
twice debug.o nvcc -arch="$arch" -g -c kernel.cu
mkdir debug-first 'debug second'
TMPDIR="$PWD/debug-first" nvcc -arch="$arch" -g -c kernel.cu -o keep.o
mv keep.o first-keep.o
TMPDIR='debug second' nvcc -arch="$arch" -g -c -DUNUSED=1 kernel.cu -o keep.o
cmp first-keep.o keep.o

# Put a source location under the chosen keep path in the host's line table.
# Its directory in DWARF proves that the compiler received the exact source prefix.
odd="$PWD/"$'quote"\'$(touch map-evaluated),%\\é'
mkdir "$odd"
touch host.cpp
host=(nvcc -arch="$arch" -g -c host.cpp -o host.o)
TMPDIR="$odd" "${host[@]}" --dryrun 2> host.plan
name=$(LC_ALL=C grep -Eo 'nvcc-keep-[0-9a-f]{16}' host.plan | sort -u)
location="$odd/$name/generated.cpp"
location=${location//\\/\\\\}
printf '#line 1 "%s"\nint host() { return 42; }\n' "${location//\"/\\\"}" > host.cpp
TMPDIR="$odd" "${host[@]}"
readelf --debug-dump=rawline --wide host.o > host.lines
grep -Eq '[[:space:]]/usr/src/\.nvcc-keep$' host.lines
mv host.o compiled.o
LC_ALL=C awk '/^#\$ / && /host\.cpp/ && /-fdebug-prefix-map=/ { print substr($0, 4) }' host.plan | TMPDIR="$odd" sh
cmp compiled.o host.o
test ! -e map-evaluated
test -z "$(find debug-first 'debug second' "$odd" -mindepth 1 -print -quit)"

env -u TMPDIR nvcc --dryrun -arch="$arch" -g -c host.cpp -o host.o 2> default.plan
grep -Fq -- '-fdebug-prefix-map=/tmp/nvcc-keep-' default.plan
nvcc --dryrun --keep-dir debug-first -arch="$arch" -g -c host.cpp -o host.o 2> caller.plan
if grep -Fq -- '=/usr/src/.nvcc-keep' caller.plan; then exit 1; fi

twice relocatable.o nvcc -arch="$arch" -rdc=true -c caller.cu
# CMake compiles sources that are not named *.cu in this way.
cp kernel.cu kernel.cpp
twice language.o nvcc -arch="$arch" -x cu -c kernel.cpp
sources=(kernel.cu)
if "$seeds"; then
  sources+=(templates.cu)
fi
cp "${sources[-1]}" kernel-no-extension
twice extensionless.o nvcc -arch="$arch" -x cu -c kernel-no-extension
mkdir pre-include
printf '%s\n' '#define PRE_INCLUDED 1' > pre-include/kernel.cu
twice pre-include.o nvcc -arch="$arch" -include pre-include/kernel.cu -c kernel.cu
cp kernel.cu "source with spaces.cu"
printf '%s\n' "-arch=$arch -g -c \"source with spaces.cu\"" > nvcc.optf
twice options.o nvcc -optf nvcc.optf
# Without -c, the objects are intermediate files as well.
twice result nvcc -arch="$arch" kernel.cu
if "$seeds"; then
  twice templates.o nvcc -arch="$arch" -c templates.cu
fi

checkScratchCleanup
