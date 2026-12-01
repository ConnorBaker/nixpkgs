//! CUDA executable adapters and PTX normalization.

#[cfg(feature = "wrapper")]
pub mod adapters;
#[cfg(feature = "wrapper")]
pub mod arguments;
pub mod artifact;
pub mod ptx;

pub use tool_wrapper::path_prefix_map;
#[cfg(feature = "wrapper")]
pub use tool_wrapper::{files, process, scratch, wrap_tool};

/// A replacement for an artifact or argument only when the mapped bytes differ.
fn changed_path(paths: &path_prefix_map::PathPrefixMap, path: &[u8]) -> Option<Vec<u8>> {
    paths.remap(path).filter(|mapped| mapped != path)
}

#[cfg(test)]
mod tests;
