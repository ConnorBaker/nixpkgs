# Hashes of store paths are blanked in .note.nv.tkinfo sections, and only there.
hash=0123456789abcdfghijklmnpqrsvwxyz
printf 'nvlink\0-L %s/%s-x/lib\0' "$storeDir" "$hash" > note
echo 'int x;' | "$CC" -c -x c - -o empty.o
objcopy --add-section .note.nv.tkinfo=note --add-section .other=note empty.o note.o
FAKE=write FAKE_CONTENTS=note.o ./nvlink -o scrubbed.o
# Exercise the adapter with the same input and expected bytes under legacy cubin headers.
FAKE=write FAKE_CONTENTS=legacy-input python3 -P "$cubinVersions"
objcopy --dump-section .note.nv.tkinfo=scrubbed --dump-section .other=other scrubbed.o
sed "s/$hash/$(printf 'e%.0s' {1..32})/" note > expected
cmp scrubbed expected
cmp other note
# A close error after a successful edit fails the wrapper and leaves the named output in place.
# Trace only the wrapper and find the edited descriptor's close on this architecture.
FAKE=write FAKE_CONTENTS=note.o strace -qq -y -o calls -e trace=close ./nvlink -o close.o
closeCall=$(awk '/^close\(/ { n++ } /\/close\.o>\)/ { print n }' calls)
mv close.o expected-close.o
expect "$(FAKE=write FAKE_CONTENTS=note.o status strace -qq -y -o calls -e trace=close \
  -e inject="close:error=EIO:when=$closeCall" ./nvlink -o close.o 2>stderr.txt)" 1 "nvlink wrapper's close error"
grep -E 'close\.o>\) += -1 EIO .*INJECTED' calls
grep -F 'nvlink wrapper: error: "close.o": output close failed' stderr.txt
cmp close.o expected-close.o
# With many sections, the number of sections and the index of the section names are in the first section header.
python3 -P "$extendedElf" note.o extended.o
readelf --file-header extended.o | grep -F 'Number of section headers:         0 ('
FAKE=write FAKE_CONTENTS=extended.o ./nvlink -o scrubbed-extended.o
expect "$(grep -a -o -F "$hash" scrubbed-extended.o | wc -l)" 1 "hashes left in a file with many sections"
# The output is left as-is if nvlink fails.
expect "$(FAKE=write FAKE_CONTENTS=note.o FAKE_STATUS=1 status ./nvlink -o failed.o)" 1 "nvlink's exit status"
cmp failed.o note.o

# Anything else the wrapper doesn't expect fails the link, before nvlink runs where possible.
printf 'INPUT(%s/%s-x)\n' "$storeDir" "$hash" > text
editError='"result": output edit failed'
FAKE=write FAKE_CONTENTS=text expectFailure "$editError (the non-ELF output contains a possible Nix store reference), output path was unlinked" \
  ./nvlink -o result
printf '\x7fELF' > truncated
FAKE=write FAKE_CONTENTS=truncated expectFailure "$editError (the output is a malformed ELF file), output path was unlinked" ./nvlink -o result
{ printf '\x7fELF\x01\x01'; head -c 58 /dev/zero; } > elf32
FAKE=write FAKE_CONTENTS=elf32 expectFailure "$editError (the output isn't a 64-bit little-endian ELF file), output path was unlinked" ./nvlink -o result
FAKE=exit FAKE_STATUS=0 expectFailure '"/dev/null": output is not a regular file' ./nvlink -o /dev/null
echo kept > kept
FAKE=exit FAKE_STATUS=0 expectFailure '"kept": producer output is absent or unchanged' ./nvlink -o kept
expect "$(cat kept)" kept "an output nvlink didn't write"
rm log
FAKE=exit FAKE_STATUS=0 expectFailure '"-o" is missing its value' ./nvlink -o
printf '%s' '-o' > operand.optf
FAKE=exit FAKE_STATUS=0 expectFailure 'response file "operand.optf": "-o" is missing its value' \
  ./nvlink -optf operand.optf
printf '%s' '-o "unterminated' > unterminated.optf
FAKE=exit FAKE_STATUS=0 expectFailure 'response file "unterminated.optf": an options file ends in a backslash or a quotation' \
  ./nvlink -optf unterminated.optf
printf '%s' '-optf self.optf' > self.optf
FAKE=exit FAKE_STATUS=0 expectFailure 'response file "self.optf": options files are nested too deeply' ./nvlink -optf self.optf
FAKE=exit FAKE_STATUS=0 expectFailure 'response file "/dev/fd/' ./nvlink -optf <(echo -o result)
FAKE=exit FAKE_STATUS=0 expectFailure 'response file "missing.optf":' \
  ./nvlink -optf missing.optf
# A missing earlier entry is reported before the parser reaches a stray quote.
FAKE=exit FAKE_STATUS=0 expectFailure 'response file "missing.optf":' \
  ./nvlink --options-file='missing.optf,"later'
FAKE=exit FAKE_STATUS=0 expectFailure 'stray double quote in CUDA options-file list' \
  ./nvlink --options-file=', "", "missing'
if [[ -e log ]]; then
  nixErrorLog "expected nvlink not to run"
  exit 1
fi
