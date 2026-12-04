nvcc -arch="$arch" -rdc=true -c caller.cu answer.cu
link() {
  nvlink --arch="$arch" caller.o answer.o -L "$cudadevrtDir" "${@:2}"
  checkNotes "$1"
}
link a -o a
link b -o=b
link c --output-file c
link d --output-file=d
link e -o ignored -o e

# Double quotes group, a backslash escapes (dropping escaped double quotes), and options files may include others.
printf '%s\n' '-o "f g"' > quoted.optf
printf '%s\n' '-o h\ i' > escaped.optf
printf '%s\n' '-o "j\"k"' > escaped-quote.optf
printf '%s\n' "-L \"$cudadevrtDir\"" '-optf quoted.optf' > nested.optf
link "f g" -optf quoted.optf
link "h i" -optf escaped.optf
link jk -optf escaped-quote.optf
link "f g" --options-file=nested.optf
link "h i" -optf nested.optf,,escaped.optf

# Unquoted escaped edge blanks are trimmed. Quoted blanks and the literal
# backslash-quote from a three-backslash run survive in the vendor's filename.
printf '%s\n' '-o \ trimmed\  -L .' > edge.optf
link trimmed -optf edge.optf
printf '%s\n' '-o " quoted "' > edge.optf
link ' quoted ' -optf edge.optf
printf '%s\n' '-o slash\\\"quote' > edge.optf
link 'slash\"quote' -optf edge.optf

# Only the hashes change, to e's (octal 145): the output is otherwise the same as nvlink's.
(exec -a nvlink "$toolkit/bin/.nvlink-wrapped" --arch="$arch" caller.o answer.o -L "$cudadevrtDir" -o unwrapped)
[[ $(stat -c %s a) == $(stat -c %s unwrapped) ]]
cmp -l a unwrapped > differences || true
awk '$2 != 145 { print "unexpected difference: " $0; exit 1 }' differences
if "$recordsCommandLine"; then
  [[ -s differences ]]
fi

# A host linker script is written as-is.
nvlink -ghls lcs-abs -o wrapped.ld
"$toolkit/bin/.nvlink-wrapped" -ghls lcs-abs -o unwrapped.ld
cmp wrapped.ld unwrapped.ld

# The script mode operand is optional. A following -o is an option.
expectFailure '"/dev/null": output is not a regular file' nvlink -ghls -o /dev/null

nvlink --version
# Once the wrapper sees a query, nvlink owns the diagnostics for later options.
printf '%s\n' --version > query.optf
query=(-optf query.optf -optf missing.optf)
vendor_status=0
(exec -a nvlink "$toolkit/bin/.nvlink-wrapped" "${query[@]}") > vendor.out 2> vendor.err || vendor_status=$?
wrapper_status=0
nvlink "${query[@]}" > wrapper.out 2> wrapper.err || wrapper_status=$?
[[ $wrapper_status == "$vendor_status" ]]
cmp vendor.out wrapper.out
cmp vendor.err wrapper.err
