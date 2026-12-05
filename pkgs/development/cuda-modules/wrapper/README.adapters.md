# CUDA adapters

The [`cuda-tool-wrapper` crate](./rust) contains the NVIDIA-specific
response-file parser, PTX source metadata editor, and executable adapters.
Link the [pinned library source](./README.rust.md#building-with-cargo) into
[`rust/`](./rust), then run this there to build the adapters and shared runner.

```sh
cargo build --locked --release --features wrapper --bins
```

Install each adapter using the [adjacent-executable layout](./README.md).
Keep the staged toolkit's directory structure intact so `nvcc` and the other
tools can locate their own executables and libraries. `nvcc` uses its
installed public path as `argv[0]` to find its toolkit profile.

The `nvcc` and `ptxas` launchers share the `cuda-wrapper` binary.
The [package](../packages/cuda_nvcc/package.nix) installs them using
[`installCudaLauncher`](../packages/cuda_nvcc/install-launcher.sh) and generates
each operand table after fixing the vendor binaries' interpreters. The launcher
passes the table, tool-specific settings, and the installed path as arguments.
The runner uses the basename to select the adapter and finds the vendor
executable beside the launcher, including when invoked through a symlink.

| Adapter | Public executable | Behavior |
| --- | --- | --- |
| `cuda-wrapper` | `nvcc` | Selects the configured host compiler, stabilizes intermediate names and seeds where applicable, and remaps source paths in standalone PTX. |
| `nvlink-wrapper` | `nvlink` | Clears Nix store hashes in the cubin's toolkit-info note, including inherited notes. |
| `cuda-wrapper` | `ptxas` | Remaps PTX source paths and can supply stable source metadata. |
| `fatbinary-wrapper` | `fatbinary` | Remaps matching image identifiers and source paths in embedded PTX. |
| `nvprune-wrapper` | `nvprune` | Zeros dates, UIDs, and GIDs in archive member and symbol table headers. |
| `cuda-frontend-wrapper` | `cudafe++`, `cicc` | Remaps source paths used for internal names. For `cicc`, it can also stabilize the working directory recorded in debug and LTO metadata. |

Adapters read `BUILD_PATH_PREFIX_MAP` at invocation time.

Rewritten options files are replayed at their original position through
anonymous file descriptors. Nested files retain their boundaries. When
normalization is active, unreadable options files and replacements that
cannot be represented in them produce an error.

CUDA options files separate words at unquoted spaces, tabs, carriage returns,
and line feeds. Vertical tabs and form feeds are ordinary bytes. In the
tested nvlink and ptxas versions, an escaped unquoted space or tab at a word
edge can disappear. Double quotes can preserve edge blanks. For example,
`-o A\  ` before a newline selects `A`, while `-o "A "` selects a name
ending in a space. Rewritten files encode trailing backslashes outside the
closing double quote. A literal double quote in a rewritten word requires an
immediately preceding backslash. Options files can end in NUL padding. A NUL
followed by any non-NUL byte is rejected during inspection. CUDA readers
can resume within the same physical line after an interior NUL. For example,
in a CUDA 13.5.37 file containing `-optf A`, NUL, a run of `x` bytes, and
`\nB\n`, nvlink and ptxas requested `AB` with 990 copies of `x`, `A` with
991 and `Ax` with 992. Trailing NUL padding produced the same linked and
assembled bytes as unpadded input in tests of CUDA 11.0, 11.8, 12.6, 13.4,
and 13.5. In `NVCC_PREPEND_FLAGS` and
`NVCC_APPEND_FLAGS`, nvcc separates words at unquoted spaces and tabs and
retains the original quotes and backslashes.

The `--options-file` operand is a list of filenames. CUDA splits at commas
outside double quotes, removes the grouping quotes, and trims spaces and tabs
from each decoded filename. Empty fields are skipped. For example, the single
argv operand `  "a,b" , , c ` opens `a,b`, then `c`. A backslash outside
quotes is literal. Inside quotes, a double quote immediately following a
backslash keeps both bytes in the filename. An unmatched quote fails when the
tool reaches that field, after processing all earlier files. Inside an options
file the word decoder runs first, so this list grammar receives its decoded
word. Rewriting a referenced file replaces just its field with a descriptor
path and retains surrounding padding, commas, and untouched field spellings.
The wrapper requires regular options files. CUDA 13.5.37 nvlink on Linux
accepted a directory named as an option file as though it were empty.

Output adapters honor the last explicit `-o` or `--output-file`, including
options files. The `nvcc` PTX adapter also recognizes its default output names.
Requested PTX path remapping also applies to `nvcc -o -` and `ptxas -`.
Informational calls such as `--version` skip editing. Binary edits preserve
field sizes. Standalone PTX can change size. Keep options files stable for the
duration of a call and give independent builds separate outputs.

See [the JIT guide](./README.jit.md) for tools that compile, link, or assemble in
process.

TensorRT engine builds through `trtexec` need a separate policy for tactic
selection. GPU timing noise can change which tactics the builder selects, and
a cache miss can trigger fresh profiling. NVIDIA's editable timing cache lets
an application pin the selected tactics.
[TensorRT reproducible builds](https://docs.nvidia.com/deeplearning/tensorrt/latest/inference-library/precision-control.html#algorithm-selection-and-reproducible-builds)
