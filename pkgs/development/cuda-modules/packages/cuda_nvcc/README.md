# cuda_nvcc

The package installs static adapters beside the vendor programs. Its executable inventory is checked at build time.
See the [CUDA wrapper guide](../../wrapper/README.md) for the installer and adapter APIs.

## nvcc wrapper

The wrapper supplies a compatible host compiler and uses locked intermediate directories to keep
PID-based filenames out of artifacts. CUDA 12.9 and newer also get an automatic seed for eligible
single-source compilations. Explicit seeds and intermediate-file options take precedence.

The frontend adapters honor `BUILD_PATH_PREFIX_MAP`. Full device debug (`-G`) and standalone LTO IR also
record the working directory. For byte reproducibility, map that directory to a stable alias that resolves
to it, and use relative source paths.

```sh
BUILD_PATH_PREFIX_MAP="/proc/self/cwd=$(pwd -P)" nvcc -G -cubin kernel.cu
```

## nvlink wrapper

`nvlink` can record its arguments, including library search paths, in cubin toolkit notes. The wrapper blanks
Nix store hashes in those notes while preserving the layout of the cubin. Use `cuobjdump -elf` to inspect
the recorded arguments.

### Cubin header versions

A cubin can be valid CUDA linker output even when its 32-bit ELF object version
(`e_version`) differs from `EV_CURRENT` (1). The separate ELF identification byte
(`EI_VERSION`) remains 1. Some CUDA 11 and 12 targets put the toolkit release in
`e_version`, encoded as `major * 10 + minor`. For example, 115 means CUDA 11.5
and 128 (hex `0x80`) means CUDA 12.8. These are vendor encodings of a field that
the generic ELF ABI uses for the object format version. [ELF header specification](https://gabi.xinuos.com/elf/02-eheader.html)

Requiring `e_version == 1` caused the wrapper to reject a successfully linked CUDA
12.6 cubin and remove the output, even though it contained no toolkit note. The
same check in `cuda-rust` caused its finalizer to reject a CUDA 12.8 `nvJitLink`
result for `sm_86` which `cuobjdump` could read. Its merged fix recognizes
120–129 for CUDA ABI 7. This wrapper also recognizes the released CUDA 11 series
(11.0 through 11.8). [Finalizer reproduction](https://github.com/NVIDIA/cuda-rust/issues/621)
· [Merged validator](https://github.com/NVIDIA/cuda-rust/pull/622/files)
· [Toolkit releases](https://developer.nvidia.com/cuda-toolkit-archive)

The wrapper uses the header of the produced file to choose the rule. The standard
version 1 takes the ordinary ELF64 little-endian path. For a toolkit-encoded
version, the file must be an executable (`ET_EXEC`) for `EM_CUDA`, with OSABI
`0x33`, ABI version 7, and `e_version` in 110–118 or 120–129. Both paths check
the section names, file bounds and overlaps before editing. A well-formed cubin without
`.note.nv.tkinfo` passes through byte for byte. The target can change the encoding
even within the same toolkit release.

| nvlink release | Target | Cubin ABI version | `e_version` |
| --- | --- | ---: | ---: |
| Every 11.x minor, 11.0–11.8 | `sm_75` | 7 | 110–118 respectively |
| 12.6, 12.8, 12.9 | `sm_75` | 7 | 126, 128, 129 respectively |
| 12.8, 12.9 | `sm_100` | 8 | 1 |
| 13.4, 13.5 | `sm_80`, `sm_100` | 8 | 1 |

Wrapped and direct nvlink runs on aarch64 produced byte-identical cubins without
a toolkit note for CUDA 11.0.221, 11.5.119 and 11.8.89 at `sm_75`.
CUDA 13 outputs with `e_version == 1` already use the ordinary rule.
The historical exception ends at 129. [Upstream maintainer’s rationale](https://github.com/NVIDIA/cuda-rust/pull/622#issuecomment-5151435474)

## ptxas and fatbinary wrappers

`ptxas`, `fatbinary`, and `nvcc --ptx` remap textual source paths with `BUILD_PATH_PREFIX_MAP`.
On CUDA releases before 13.4, the `ptxas` adapter also prevents line tables from inheriting source file
timestamps from the filesystem.

## Testing

Run `nix-build -A cudaPackages.cuda_nvcc.tests.<name>`. The [test definitions](./tests.nix) cover compiler
reproducibility, toolkit notes, path mapping, and process handling. The `gpuCheck` attribute runs on a GPU.
