pub use tool_wrapper::artifact::{Artifact, edit_elf_sections, is_elf, normalize_archive_metadata};
pub use tool_wrapper::nix_store::blank_store_hashes;

use std::io;
use tool_wrapper::artifact::{ElfHeaderVersion, edit_elf_sections_with_versions};

fn legacy_cubin(header: ElfHeaderVersion) -> bool {
    const ET_EXEC: u16 = 2;
    const EM_CUDA: u16 = 190;
    header.file_type == ET_EXEC
        && header.machine == EM_CUDA
        && header.os_abi == 0x33
        && header.abi_version == 7
        && matches!(header.version, 110..=118 | 120..=129)
}

/// Blank Nix store hashes in each toolkit-info note of a linked cubin.
pub fn scrub_toolkit_notes(cubin: &mut Artifact<'_>) -> io::Result<bool> {
    edit_elf_sections_with_versions(cubin, b".note.nv.tkinfo", legacy_cubin, blank_store_hashes)
}
