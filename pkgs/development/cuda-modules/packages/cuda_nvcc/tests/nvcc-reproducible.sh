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
mkdir debug-first 'debug second' 'debug,host'
TMPDIR="$PWD/debug-first" nvcc -v -arch="$arch" -g -c kernel.cu -o keep.o 2> compile-keep.txt
mv keep.o first-keep.o
TMPDIR="$PWD/debug second" nvcc -arch="$arch" -g -c -DUNUSED=1 kernel.cu -o keep.o
cmp first-keep.o keep.o
TMPDIR="$PWD/debug-first" nvcc -v -arch="$arch" -g -c kernel.cu -o keep.o --dryrun 2> dryrun-keep.txt
for plan in compile-keep.txt dryrun-keep.txt; do
  grep -Eo -- '-fdebug-prefix-map=[^ ]+/nvcc-keep-[0-9a-f]+=/usr/src/\.nvcc-keep' "$plan" | sort -u > "$plan.map"
  test -s "$plan.map"
done
cmp compile-keep.txt.map dryrun-keep.txt.map
printf 'int host() { return 42; }\n' > host.cpp
TMPDIR="$PWD/debug,host" nvcc -arch="$arch" -g -c host.cpp -o host.o
test -z "$(find debug-first 'debug second' 'debug,host' -mindepth 1 -print -quit)"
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
